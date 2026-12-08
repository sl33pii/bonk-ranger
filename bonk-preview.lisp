;;;; bonk-preview.lisp
;;;;
;;;; File preview for Lem's directory-mode, like ranger and yazi: with the
;;;; cursor on an entry, a column on the right shows its contents.
;;;; Load it from your init.lisp; to turn it all off, remove that line.
;;;; See README.md for installation and settings.
;;;;
;;;;   bonk-ranger  opens the current directory with the preview on (bind it
;;;;                to a key of your choice); on the left there is also a
;;;;                column with the parent directory
;;;;   i            turns it on or off
;;;;   J / K        scrolls the preview half a page
;;;;
;;;; How it works: after each command (`*post-command-hook*') it looks at which
;;;; file is under the cursor.  If it changed, an idle timer is armed; when it
;;;; fires, a separate thread reads the file (or runs the external program)
;;;; and returns a "plan" (header, lines, image) that the editor thread
;;;; paints into the *preview* buffer.  The editor never waits for a file.
;;;;
;;;; Internal Lem symbols it uses (the ones that may break on an update):
;;;; lem/directory-mode/internal::insert-file-write-date and ::insert-icon,
;;;; lem/buffer/internal::tmlanguage, and lem-sdl2::char-width / ::char-height.

(in-package :lem-user)

;;; ---------------------------------------------------------------------------
;;; Settings
;;; ---------------------------------------------------------------------------
(defvar *bonk-preview-delay* 150
  "Milliseconds of idle time before previewing (ranger-preview-delay).")

(defvar *bonk-preview-width* 55/100
  "Fraction of the screen width taken by the preview (ranger-width-preview).")

(defvar *bonk-preview-parent-width* 15/100
  "Fraction of the screen width taken by the parent directory column, to
the left of the listing.  With NIL there is no parent column.")

(defvar *bonk-preview-max-bytes* (* 64 1024)
  "Only this many bytes of a text file are read.")

(defvar *bonk-preview-max-columns* 300
  "Text lines are cut at this many columns.")

(defvar *bonk-preview-max-lines* 200
  "Maximum number of entries of a directory and of lines of an external program.")

(defvar *bonk-preview-timeout* 3
  "Seconds an external program is allowed to run.")

(defvar *bonk-preview-excluded-extensions* '("iso")
  "Extensions for which only the name and size are shown: they are neither
read nor passed to any program.")

(defvar *bonk-preview-compact-listing* t
  "If not NIL, the listing loses its date column while the preview is open,
so that it fits in what is left of the screen.")

(defvar *bonk-preview-cache-directory*
  (merge-pathnames ".cache/lem-preview/" (user-homedir-pathname))
  "Where the thumbnails of images and PDFs are kept.")

(defvar *bonk-preview-kinds*
  '((:image "png" "jpg" "jpeg" "bmp" "gif" "webp" "svg")
    (:pdf "pdf")
    (:tar "tar" "tgz" "tar.gz" "txz" "tar.xz" "tar.zst" "tbz2" "tar.bz2")
    (:archive "zip" "jar" "7z" "rar")
    (:media "mp4" "mkv" "webm" "mov" "avi" "mp3" "flac" "ogg" "opus" "wav" "m4a"))
  "Kind of preview by how the name ends.  Anything not listed here is
treated as text, or as binary if it has a NUL byte near the start.")

(define-attribute bonk-preview-header-attribute
  (t :foreground :base0D :bold t))

(define-attribute bonk-preview-note-attribute
  (t :foreground :base03))

(define-attribute bonk-preview-current-attribute
  (t :reverse t :bold t))

;;; ---------------------------------------------------------------------------
;;; State
;;; ---------------------------------------------------------------------------
(defvar *bonk-preview-on* nil
  "Not NIL while the preview is on.")

(defvar *bonk-preview-buffer* nil)

(defvar *bonk-preview-shown* nil
  "The file being shown (or that was asked to be shown).")

(defvar *bonk-preview-generation* 0
  "Goes up with each request; a result from an old generation is dropped.")

(defvar *bonk-preview-timer* nil)

(defvar *bonk-preview-listing-window* nil
  "The last directory window the preview was made from.")

(defvar *bonk-preview-saved-inserters* nil
  "The columns of the listing before its date was removed.")

(defvar *bonk-preview-parent-buffer* nil)

(defvar *bonk-preview-parent-shown* nil
  "Which directory (and which hidden-files setting) the parent column is for.")

(defvar *bonk-preview-parent-generation* 0)

(defun bonk/preview-show-hidden-p ()
  "Whether directory-mode is showing hidden files: the value of
`*bonk-dired-show-hidden*' if your config defines it, otherwise NIL."
  (and (boundp '*bonk-dired-show-hidden*)
       (symbol-value '*bonk-dired-show-hidden*)))

(defun bonk/preview-key (file)
  "What identifies a painted preview: the file and the hidden-files setting
(toggling it changes what a directory shows without moving the cursor)."
  (and file (cons file (bonk/preview-show-hidden-p))))

(defun bonk/preview-directory-buffer-p (buffer)
  (eq (buffer-major-mode buffer) 'lem/directory-mode/mode:directory-mode))

(defun bonk/preview-buffer ()
  (if (and *bonk-preview-buffer*
           (not (deleted-buffer-p *bonk-preview-buffer*)))
      *bonk-preview-buffer*
      (let ((buffer (make-buffer "*preview*" :temporary t :enable-undo-p nil)))
        (setf (variable-value 'line-wrap :buffer buffer) nil)
        (setf (buffer-read-only-p buffer) t)
        (setf *bonk-preview-buffer* buffer))))

(defun bonk/preview-window ()
  "The right side window, if it is the preview's."
  (let ((window (frame-rightside-window (current-frame))))
    (and window
         *bonk-preview-buffer*
         (eq (window-buffer window) *bonk-preview-buffer*)
         window)))

(defun bonk/preview-parent-buffer ()
  (if (and *bonk-preview-parent-buffer*
           (not (deleted-buffer-p *bonk-preview-parent-buffer*)))
      *bonk-preview-parent-buffer*
      (let ((buffer (make-buffer "*preview-parent*" :temporary t :enable-undo-p nil)))
        (setf (variable-value 'line-wrap :buffer buffer) nil)
        (setf (buffer-read-only-p buffer) t)
        (setf *bonk-preview-parent-buffer* buffer))))

(defun bonk/preview-parent-window ()
  "The left side window, if it is the parent column's (and not filer's)."
  (let ((window (frame-leftside-window (current-frame))))
    (and window
         *bonk-preview-parent-buffer*
         (eq (window-buffer window) *bonk-preview-parent-buffer*)
         window)))

;;; ---------------------------------------------------------------------------
;;; Making the plan (runs in a separate thread: no buffer is touched here)
;;; ---------------------------------------------------------------------------
;;; A plan is a plist:
;;;   :header  the first line
;;;   :lines   list of strings, or of (STRING . ATTRIBUTE)
;;;   :mode    major mode whose highlighting is used (text only)
;;;   :image   PNG file drawn under the header (SDL2 only)

(defun bonk/preview-native (pathname)
  "PATHNAME as the system wants it, without the trailing slash of directories."
  (let ((name (uiop:native-namestring pathname)))
    (if (and (< 1 (length name))
             (char= #\/ (char name (1- (length name)))))
        (subseq name 0 (1- (length name)))
        name)))

(defun bonk/preview-basename (native)
  (let ((slash (position #\/ native :from-end t)))
    (if slash (subseq native (1+ slash)) native)))

(defun bonk/preview-human-size (bytes)
  "BYTES as the directory-mode listing writes it (which rounds up)."
  (loop :for unit :in '("T" "G" "M" "k")
        :for value := (expt 1024 4) :then (/ value 1024)
        :when (<= value bytes)
          :do (return (format nil "~D~A" (1+ (floor bytes value)) unit))
        :finally (return (format nil "~D B" bytes))))

(defun bonk/preview-file-type (stat)
  (let ((format (logand (sb-posix:stat-mode stat) sb-posix:s-ifmt)))
    (cond ((= format sb-posix:s-ifreg) :file)
          ((= format sb-posix:s-ifdir) :directory)
          ((= format sb-posix:s-iflnk) :link)
          ((= format sb-posix:s-ififo) :fifo)
          ((= format sb-posix:s-ifsock) :socket)
          ((= format sb-posix:s-ifchr) :character-device)
          ((= format sb-posix:s-ifblk) :block-device)
          (t :other))))

(defun bonk/preview-kind-by-name (name)
  "The kind of `*bonk-preview-kinds*' that matches NAME, or NIL."
  (let ((name (string-downcase name)))
    (flet ((ends-with-p (extension)
             (alexandria:ends-with-subseq (format nil ".~A" extension) name)))
      (cond ((some #'ends-with-p *bonk-preview-excluded-extensions*) :excluded)
            (t (loop :for (kind . extensions) :in *bonk-preview-kinds*
                     :when (some #'ends-with-p extensions)
                       :do (return kind)))))))

(defun bonk/preview-wrap (text columns)
  "Splits TEXT into lines of at most COLUMNS columns, at the spaces."
  (let ((columns (max 20 columns))
        (lines '())
        (line ""))
    (dolist (word (uiop:split-string text :separator '(#\space #\tab)))
      (cond ((string= word ""))
            ((string= line "") (setf line word))
            ((<= (+ (length line) 1 (length word)) columns)
             (setf line (format nil "~A ~A" line word)))
            (t (push line lines)
               (setf line word))))
    (unless (string= line "") (push line lines))
    (nreverse lines)))

(defun bonk/preview-note (text)
  (cons text 'bonk-preview-note-attribute))

(defun bonk/preview-run (command &key (max-lines *bonk-preview-max-lines*) merge-stderr)
  "Runs COMMAND (list of arguments, no shell) with `timeout' in front.
Returns its first MAX-LINES lines, whether there were more, and whether the
clock cut it.  As soon as there are enough lines it stops reading and the
program dies."
  (let* ((process (uiop:launch-program
                   (list* "timeout" (princ-to-string *bonk-preview-timeout*) command)
                   :input nil
                   :output :stream
                   :error-output (if merge-stderr :output nil)
                   :external-format '(:utf-8 :replacement #\?)))
         (lines '())
         (more nil)
         (status nil))
    (unwind-protect
         (loop :with stream := (uiop:process-info-output process)
               :for line := (read-line stream nil)
               :while line
               :do (when (<= max-lines (length lines))
                     (setf more t)
                     (return))
                   (push (string-right-trim '(#\return) line) lines))
      (when more
        (ignore-errors (uiop:terminate-process process)))
      (ignore-errors (uiop:close-streams process))
      (setf status (ignore-errors (uiop:wait-process process))))
    (values (nreverse lines) more (and (not more) (eql status 124)))))

(defun bonk/preview-run-lines (command columns &rest keys &key filter &allow-other-keys)
  "The lines of COMMAND ready for the plan, with their notes at the end.
FILTER, if given, transforms each line before it is cut."
  (multiple-value-bind (lines more timed-out)
      (apply #'bonk/preview-run command (alexandria:remove-from-plist keys :filter))
    (let ((lines (mapcar (lambda (line)
                           (bonk/preview-cut-line (if filter (funcall filter line) line)
                                                  columns))
                         lines)))
      ;; Drop the blank lines at the end (pdftotext ends each page that way).
      (loop :while (and lines (string= "" (string-trim " " (car (last lines)))))
            :do (setf lines (butlast lines)))
      (append lines
              (cond (more (list (bonk/preview-note "… (more)")))
                    (timed-out
                     (list (bonk/preview-note
                            (format nil "no preview: ~A took more than ~D s"
                                    (first command) *bonk-preview-timeout*))))
                    ((null lines)
                     (list (bonk/preview-note
                            (format nil "no preview: ~A printed nothing"
                                    (first command))))))))))

(defun bonk/preview-cut-line (line columns)
  "LINE without control characters and cut at COLUMNS columns."
  (let ((line (remove-if (lambda (character) (< (char-code character) 32))
                         (substitute #\space #\tab line))))
    (if (< columns (length line))
        (concatenate 'string (subseq line 0 (max 0 (1- columns))) "…")
        line)))

;;; --- text ------------------------------------------------------------------
(defun bonk/preview-read-head (native limit)
  "The first LIMIT bytes of NATIVE."
  (with-open-file (in (uiop:parse-native-namestring native)
                      :element-type '(unsigned-byte 8))
    (let* ((bytes (make-array limit :element-type '(unsigned-byte 8)))
           (end (read-sequence bytes in)))
      (subseq bytes 0 end))))

(defun bonk/preview-binary-p (bytes)
  (find 0 bytes :end (min (length bytes) 8192)))

(defun bonk/preview-text-lines (bytes truncated)
  (let* ((text (sb-ext:octets-to-string
                bytes :external-format '(:utf-8 :replacement #\replacement_character)))
         (lines (uiop:split-string text :separator '(#\newline))))
    ;; A cut file ends in the middle of a line (and maybe of a character).
    (when (and truncated (rest lines))
      (setf lines (butlast lines)))
    (when (and (rest lines) (string= "" (car (last lines))))
      (setf lines (butlast lines)))
    (mapcar (lambda (line)
              (let ((line (remove #\return line)))
                (if (< *bonk-preview-max-columns* (length line))
                    (concatenate 'string (subseq line 0 *bonk-preview-max-columns*) "…")
                    line)))
            lines)))

(defun bonk/preview-text-plan (native name size header)
  (let* ((bytes (bonk/preview-read-head native *bonk-preview-max-bytes*))
         (truncated (< (length bytes) size)))
    (if (bonk/preview-binary-p bytes)
        nil
        (let ((mode (get-file-mode name)))
          (list :header (format nil "~A · ~A" header
                                (if mode (mode-name mode) "text"))
                :mode mode
                :lines (append
                        (bonk/preview-text-lines bytes truncated)
                        (when truncated
                          (list (bonk/preview-note
                                 (format nil "… (first ~D KB only)"
                                         (floor (length bytes) 1024)))))))))))

;;; --- directories -----------------------------------------------------------
(defun bonk/preview-entry-name (pathname)
  "The name of PATHNAME as a listing shows it: directories with a slash."
  (let ((name (bonk/preview-basename (bonk/preview-native pathname))))
    (if (uiop:directory-pathname-p pathname)
        (format nil "~A/" name)
        name)))

(defun bonk/preview-hidden-entry-p (entry)
  (let ((name (bonk/preview-entry-name entry)))
    (and (plusp (length name))
         (char= #\. (char name 0)))))

(defun bonk/preview-directory-plan (pathname header show-hidden)
  (let* ((entries (list-directory (uiop:ensure-directory-pathname pathname)))
         (entries (if show-hidden
                      entries
                      (remove-if #'bonk/preview-hidden-entry-p entries)))
         (count (length entries))
         (shown (subseq entries 0 (min count *bonk-preview-max-lines*))))
    (list :header (format nil "~A · ~D entr~:@P" header count)
          :lines (append
                  (mapcar (lambda (entry)
                            (list :entry entry (bonk/preview-entry-name entry)))
                          shown)
                  (cond ((zerop count) (list (bonk/preview-note "empty")))
                        ((< (length shown) count)
                         (list (bonk/preview-note
                                (format nil "… and ~D more" (- count (length shown)))))))))))

(defun bonk/preview-parent-plan (directory show-hidden)
  "The plan of the parent column of DIRECTORY: what is in the directory
above, with DIRECTORY marked.  :current is the line (from 0) where it falls.
Of a huge parent only the `*bonk-preview-max-lines*' entries around it are
shown."
  (let* ((directory (uiop:ensure-directory-pathname directory))
         (parent (uiop:pathname-parent-directory-pathname directory))
         (name (bonk/preview-entry-name directory)))
    (if (equal parent directory)
        (list :header "/" :lines '())   ; the root has no parent
        (let* ((entries (remove-if (lambda (entry)
                                     (and (not show-hidden)
                                          (bonk/preview-hidden-entry-p entry)
                                          (string/= name (bonk/preview-entry-name entry))))
                                   (list-directory parent)))
               (position (position name entries
                                   :key #'bonk/preview-entry-name :test #'string=))
               (start (max 0 (- (or position 0) (floor *bonk-preview-max-lines* 2))))
               (end (min (length entries) (+ start *bonk-preview-max-lines*))))
          (list :header (if (rest (pathname-directory parent))
                            (bonk/preview-entry-name parent)
                            "/")
                :current (and position (- position start))
                :lines (loop :for entry :in (subseq entries start end)
                             :for index :from start
                             :collect (list :entry entry (bonk/preview-entry-name entry)
                                            (eql index position))))))))

;;; --- everything else: external programs ------------------------------------
(defun bonk/preview-binary-plan (native header columns)
  (list :header (format nil "~A · binary" header)
        :lines (if (exist-program-p "file")
                   (loop :for line :in (bonk/preview-run (list "file" "-b" "--" native)
                                                         :max-lines 5)
                         :append (bonk/preview-wrap line columns))
                   '())))

(defvar *bonk-preview-cache-pruned* nil
  "Not NIL once the cache has been cleaned in this session.")

(defun bonk/preview-prune-cache ()
  "Once per session, deletes the thumbnails older than 30 days."
  (unless *bonk-preview-cache-pruned*
    (setf *bonk-preview-cache-pruned* t)
    (let ((limit (- (get-universal-time) (* 30 24 60 60))))
      (dolist (file (uiop:directory-files *bonk-preview-cache-directory* "*.png"))
        (ignore-errors
         (when (< (file-write-date file) limit)
           (delete-file file)))))))

(defun bonk/preview-thumbnail (native stat columns-px rows-px command-for)
  "The cached PNG of NATIVE at COLUMNS-PX x ROWS-PX; if missing, it is made
with the program that COMMAND-FOR returns (a function of one argument: the
output file).  Returns the name of the PNG, or NIL if it could not be made."
  (let* ((key (format nil "~16,'0X-~D-~D-~Dx~D"
                      (sxhash native) (sb-posix:stat-mtime stat)
                      (sb-posix:stat-size stat) columns-px rows-px))
         (directory (uiop:native-namestring *bonk-preview-cache-directory*))
         (png (format nil "~A~A.png" directory key))
         (temporary (format nil "~A~A.tmp.png" directory key)))
    (cond ((probe-file png) png)
          (t
           (ensure-directories-exist *bonk-preview-cache-directory*)
           (bonk/preview-prune-cache)
           (bonk/preview-run (funcall command-for temporary) :max-lines 1)
           (when (probe-file temporary)
             ;; Under another name and renamed at the end: a half-written
             ;; thumbnail is never taken as a good one.
             (rename-file temporary png)
             png)))))

(defun bonk/preview-image-plan (native stat header columns pixels)
  (let ((png (and pixels
                  (exist-program-p "magick")
                  (destructuring-bind (width height) pixels
                    (bonk/preview-thumbnail
                     native stat width height
                     (lambda (output)
                       (list "magick" "-background" "none" "-density" "96"
                             (format nil "~A[0]" native)
                             "-auto-orient"
                             "-thumbnail" (format nil "~Dx~D>" width height)
                             (format nil "png:~A" output))))))))
    (list :header (format nil "~A · image" header)
          :image png
          :lines (cond (png '())
                       ((exist-program-p "magick")
                        (bonk/preview-run-lines
                         (list "magick" "identify" "-format"
                               "%m, %w x %h px, %[bit-depth] bits, %[colorspace]\\n"
                               (format nil "~A[0]" native))
                         columns :max-lines 5))
                       (t (list (bonk/preview-note "no preview: magick is missing")))))))

(defun bonk/preview-pdf-plan (native stat header columns pixels)
  (let ((png (and pixels
                  (exist-program-p "pdftoppm")
                  (destructuring-bind (width height) pixels
                    (bonk/preview-thumbnail
                     native stat width height
                     (lambda (output)
                       ;; pdftoppm adds ".png" to the name it is given.
                       (list "pdftoppm" "-f" "1" "-l" "1" "-png" "-singlefile"
                             "-scale-to-x" (princ-to-string width)
                             "-scale-to-y" "-1"
                             native
                             (subseq output 0 (- (length output) 4)))))))))
    (list :header (format nil "~A · PDF" header)
          :image png
          :lines (cond (png '())
                       ((exist-program-p "pdftotext")
                        (bonk/preview-run-lines
                         (list "pdftotext" "-l" "2" "-layout" native "-") columns))
                       (t (list (bonk/preview-note "no preview: pdftotext is missing")))))))

(defun bonk/preview-archive-plan (kind native header columns)
  (list :header (format nil "~A · archive" header)
        :lines (cond ((eq kind :tar)
                      (bonk/preview-run-lines (list "tar" "-tf" native) columns))
                     ((exist-program-p "7z")
                      ;; "7z l -ba" puts date, attributes and sizes in fixed
                      ;; columns; the name starts at column 53.
                      (bonk/preview-run-lines (list "7z" "l" "-ba" "--" native) columns
                                              :filter (lambda (line)
                                                        (if (< 53 (length line))
                                                            (subseq line 53)
                                                            line))))
                     ((exist-program-p "zipinfo")
                      (bonk/preview-run-lines (list "zipinfo" "-1" native) columns))
                     (t (list (bonk/preview-note "no preview: 7z is missing"))))))

(defun bonk/preview-media-plan (native header columns)
  (list :header (format nil "~A · video or audio" header)
        :lines (if (exist-program-p "ffprobe")
                   (bonk/preview-run-lines (list "ffprobe" "-hide_banner" native)
                                           columns :merge-stderr t)
                   (list (bonk/preview-note "no preview: ffprobe is missing")))))

;;; --- classifying -----------------------------------------------------------
(defun bonk/preview-plan (pathname context)
  "The plan of PATHNAME.  CONTEXT is a plist with what is known about the
window: :columns, :pixels (width height, SDL2 only) and :show-hidden."
  (let* ((native (bonk/preview-native pathname))
         (name (bonk/preview-basename native))
         (columns (getf context :columns))
         (lstat (sb-posix:lstat native))
         (link-p (eq :link (bonk/preview-file-type lstat)))
         (stat (if link-p
                   (handler-case (sb-posix:stat native)
                     (sb-posix:syscall-error ()
                       (return-from bonk/preview-plan
                         (list :header (format nil "~A · broken link" name)
                               :lines (list (format nil "→ ~A" (sb-posix:readlink native)))))))
                   lstat))
         (type (bonk/preview-file-type stat))
         (target (if link-p
                     ;; Without the trailing slash the target has if it is a directory.
                     (bonk/preview-native (truename (uiop:parse-native-namestring native)))
                     native))
         (header (format nil "~A~@[ · ~A~]"
                         name
                         (and (eq type :file)
                              (bonk/preview-human-size (sb-posix:stat-size stat))))))
    (flet ((one-line (text)
             (list :header header :lines (list (bonk/preview-note text)))))
      (when link-p
        ;; The link target goes at the end of the header, which is where it
        ;; gets cut if it does not fit.
        (let ((plan (bonk/preview-plan (uiop:parse-native-namestring target) context)))
          (return-from bonk/preview-plan
            (list* :header (format nil "~A~A → ~A"
                                   name
                                   (subseq (getf plan :header)
                                           (length (bonk/preview-basename target)))
                                   target)
                   plan))))
      (case type
        (:fifo (one-line "named pipe (FIFO): not opened"))
        (:socket (one-line "socket: not opened"))
        (:character-device (one-line "character device: not opened"))
        (:block-device (one-line "block device: not opened"))
        (:other (one-line "neither file nor directory: not opened"))
        (t
         (handler-case (sb-posix:access native sb-posix:r-ok)
           (sb-posix:syscall-error ()
             (return-from bonk/preview-plan (one-line "no read permission"))))
         (if (eq type :directory)
             (bonk/preview-directory-plan (uiop:parse-native-namestring target)
                                          header (getf context :show-hidden))
             (let ((kind (bonk/preview-kind-by-name (bonk/preview-basename target)))
                   (size (sb-posix:stat-size stat)))
               (cond ((eq kind :excluded) (one-line "no preview for this extension"))
                     ((zerop size) (one-line "empty"))
                     ((eq kind :image)
                      (bonk/preview-image-plan target stat header columns
                                               (getf context :pixels)))
                     ((eq kind :pdf)
                      (bonk/preview-pdf-plan target stat header columns
                                             (getf context :pixels)))
                     ((member kind '(:tar :archive))
                      (bonk/preview-archive-plan kind target header columns))
                     ((eq kind :media)
                      (bonk/preview-media-plan target header columns))
                     ((bonk/preview-text-plan target (bonk/preview-basename target)
                                              size header))
                     (t (bonk/preview-binary-plan target header columns))))))))))

(defun bonk/preview-safe-plan (pathname context)
  "Like `bonk/preview-plan', but an error becomes a line of the plan."
  (handler-case (bonk/preview-plan pathname context)
    (error (condition)
      (list :header (bonk/preview-basename (bonk/preview-native pathname))
            :lines (list (bonk/preview-note
                          (format nil "no preview: ~A"
                                  (substitute #\space #\newline
                                              (princ-to-string condition)))))))))

(defun bonk/preview-slow-p (pathname)
  "Whether the preview of PATHNAME goes through an external program."
  (and (not (uiop:directory-pathname-p pathname))
       (member (bonk/preview-kind-by-name (bonk/preview-native pathname))
               '(:image :pdf :tar :archive :media))))

;;; ---------------------------------------------------------------------------
;;; Painting the plan (editor thread)
;;; ---------------------------------------------------------------------------
(defun bonk/preview-pixels (window)
  "Width and height in pixels of the room under the header, or NIL without SDL2."
  (declare (ignorable window))
  #+lem-sdl2
  (ignore-errors
   (list (* (lem-sdl2::char-width) (max 1 (- (window-width window) 2)))
         (* (lem-sdl2::char-height) (max 1 (- (window-height window) 3)))))
  #-lem-sdl2 nil)

(defun bonk/preview-clear-image (buffer)
  (declare (ignorable buffer))
  #+lem-sdl2
  (ignore-errors
   (lem-sdl2/graphics:clear-drawables buffer)
   (alexandria:when-let (image (buffer-value buffer 'bonk-preview-image))
     (setf (buffer-value buffer 'bonk-preview-image) nil)
     (lem-sdl2/graphics:delete-image image))))

(defun bonk/preview-draw-image (buffer window png)
  "Draws PNG centred under the header, shrunk if it does not fit."
  (declare (ignorable buffer window png))
  #+lem-sdl2
  (let* ((image (lem-sdl2/graphics:load-image png))
         (char-width (lem-sdl2::char-width))
         (char-height (lem-sdl2::char-height))
         (room-width (* char-width (window-width window)))
         (room-height (* char-height (max 1 (- (window-height window) 3))))
         (scale (min 1
                     (/ room-width (lem-sdl2/graphics:image-width image))
                     (/ room-height (lem-sdl2/graphics:image-height image))))
         (width (max 1 (floor (* scale (lem-sdl2/graphics:image-width image)))))
         (height (max 1 (floor (* scale (lem-sdl2/graphics:image-height image))))))
    (setf (buffer-value buffer 'bonk-preview-image) image)
    (lem-sdl2/graphics:draw-image buffer image
                                  :x (floor (- room-width width) 2)
                                  :y (* 2 char-height)
                                  :width width
                                  :height height)))

(defun bonk/preview-highlight (buffer window)
  "Colours BUFFER up to two screens below what WINDOW shows, with the syntax
table of the plan's mode and without turning the mode on: so its hooks do
not run and no LSP server starts.  It only colours what is missing, so
painting a big file costs the same as a small one."
  (let* ((mode (buffer-value buffer 'bonk-preview-mode))
         (table (and mode (ignore-errors (mode-syntax-table mode))))
         (parser (and table (syntax-table-parser table)))
         (done (or (buffer-value buffer 'bonk-preview-highlighted) 1))
         (goal (+ (line-number-at-point (window-view-point window))
                  (* 3 (window-height window)))))
    ;; Only the regex highlighters.  The tree-sitter one keeps one tree per
    ;; mode, not per buffer: using it here would spoil that of the open files.
    (when (and (typep parser 'lem/buffer/internal::tmlanguage)
               (< done goal))
      (with-point ((start (buffer-start-point buffer))
                   (end (buffer-start-point buffer)))
        ;; Line 1 is the header; DONE is the last line already coloured.
        (when (line-offset start done)
          (unless (line-offset end (1- goal))
            (buffer-end end))
          (setf (variable-value 'enable-syntax-highlight :buffer buffer) t)
          (unwind-protect
               (syntax-scan-region start end :syntax-table table)
            (setf (variable-value 'enable-syntax-highlight :buffer buffer) nil))))
      (setf (buffer-value buffer 'bonk-preview-highlighted) goal))))

(defun bonk/preview-insert-line (point line)
  (cond ((stringp line)
         (insert-string point line))
        ((eq :entry (first line))
         (destructuring-bind (pathname name &optional current) (rest line)
           (insert-string point " ")
           (ignore-errors (lem/directory-mode/internal::insert-icon point pathname))
           (insert-string point name
                          :attribute (cond (current 'bonk-preview-current-attribute)
                                           ((uiop:directory-pathname-p pathname)
                                            'lem/directory-mode/attributes:directory-attribute)
                                           (t
                                            'lem/directory-mode/attributes:file-attribute)))))
        (t
         (insert-string point (car line) :attribute (cdr line))))
  (insert-character point #\newline))

(defun bonk/preview-paint (plan)
  (alexandria:when-let ((window (bonk/preview-window)))
    (let* ((buffer (bonk/preview-buffer))
           (point (buffer-point buffer)))
      (bonk/preview-clear-image buffer)
      (with-buffer-read-only buffer nil
        (let ((*inhibit-read-only* t))
          (erase-buffer buffer)
          (insert-string point (or (getf plan :header) "")
                         :attribute 'bonk-preview-header-attribute)
          (insert-character point #\newline)
          (dolist (line (getf plan :lines))
            (bonk/preview-insert-line point line))
          (buffer-start point)))
      (move-point (window-view-point window) (buffer-start-point buffer))
      (setf (buffer-value buffer 'bonk-preview-mode) (getf plan :mode)
            (buffer-value buffer 'bonk-preview-highlighted) nil)
      (ignore-errors (bonk/preview-highlight buffer window))
      (alexandria:when-let (png (getf plan :image))
        (handler-case (bonk/preview-draw-image buffer window png)
          (error (condition)
            (message "Preview: could not draw the image: ~A" condition))))
      (redraw-display))))

;;; ---------------------------------------------------------------------------
;;; The parent directory column (left side window)
;;; ---------------------------------------------------------------------------
(defun bonk/preview-parent-paint (plan)
  (alexandria:when-let ((window (bonk/preview-parent-window)))
    (let* ((buffer (bonk/preview-parent-buffer))
           (point (buffer-point buffer))
           (view (window-view-point window))
           (current (getf plan :current)))
      (with-buffer-read-only buffer nil
        (let ((*inhibit-read-only* t))
          (erase-buffer buffer)
          (insert-string point (or (getf plan :header) "")
                         :attribute 'bonk-preview-header-attribute)
          (insert-character point #\newline)
          (dolist (line (getf plan :lines))
            (bonk/preview-insert-line point line))
          (buffer-start point)))
      (move-point view (buffer-start-point buffer))
      ;; If the current directory does not fit in the first screen, centre it.
      (when (and current (<= (window-height window) (+ current 2)))
        (line-offset view (- (1+ current) (floor (window-height window) 2))))
      (redraw-display))))

(defun bonk/preview-parent-open-window ()
  "Opens the parent column or gives it the width it should have.  It uses the
same window as filer (C-x d): if filer is open, it is closed."
  (let ((window (bonk/preview-parent-window))
        (width (max 12 (floor (* (display-width) *bonk-preview-parent-width*)))))
    (cond ((null window)
           (when (frame-leftside-window (current-frame))
             (delete-leftside-window))
           (make-leftside-window (bonk/preview-parent-buffer) :width width)
           (setf *bonk-preview-parent-shown* nil))
          ((/= width (window-width window))
           (window-set-size window width (window-height window))
           (balance-windows)))))

(defun bonk/preview-parent-close ()
  (incf *bonk-preview-parent-generation*)
  (setf *bonk-preview-parent-shown* nil)
  (when (bonk/preview-parent-window)
    (delete-leftside-window)))

(defun bonk/preview-parent-sync ()
  "Brings the parent column up to date with the directory of the current buffer."
  (cond ((null *bonk-preview-parent-width*)
         (bonk/preview-parent-close))
        (t
         (bonk/preview-parent-open-window)
         (let ((key (cons (buffer-directory (current-buffer))
                          (bonk/preview-show-hidden-p))))
           (unless (equal key *bonk-preview-parent-shown*)
             (setf *bonk-preview-parent-shown* key)
             (let ((generation (incf *bonk-preview-parent-generation*)))
               (call-background-job
                (lambda ()
                  (handler-case (bonk/preview-parent-plan (pathname (car key)) (cdr key))
                    (error (condition)
                      (list :header ""
                            :lines (list (bonk/preview-note
                                          (substitute #\space #\newline
                                                      (princ-to-string condition))))))))
                (lambda (plan)
                  (when (= generation *bonk-preview-parent-generation*)
                    (bonk/preview-parent-paint plan))))))))))

;;; ---------------------------------------------------------------------------
;;; Window, timer and hook
;;; ---------------------------------------------------------------------------
(defun bonk/preview-compact-listing (on)
  "Removes (ON) or gives back the date column of the directory listing."
  (let ((date #'lem/directory-mode/internal::insert-file-write-date))
    (cond ((and on *bonk-preview-compact-listing* (null *bonk-preview-saved-inserters*))
           (setf *bonk-preview-saved-inserters*
                 lem/directory-mode/internal:*file-entry-inserters*)
           (setf lem/directory-mode/internal:*file-entry-inserters*
                 (remove date *bonk-preview-saved-inserters*))
           (lem/directory-mode/internal:update-all-buffers))
          ((and (not on) *bonk-preview-saved-inserters*)
           (setf lem/directory-mode/internal:*file-entry-inserters*
                 *bonk-preview-saved-inserters*)
           (setf *bonk-preview-saved-inserters* nil)
           (lem/directory-mode/internal:update-all-buffers)))))

(defun bonk/preview-open-window ()
  "Opens the column, or gives it the width it should have if the screen changed."
  (let ((window (bonk/preview-window))
        (width (max 20 (floor (* (display-width) *bonk-preview-width*)))))
    (cond ((null window)
           (make-rightside-window (bonk/preview-buffer) :width width))
          ((/= width (window-width window))
           (window-set-size window width (window-height window))
           (window-set-pos window (- (display-width) width) (window-y window))
           (balance-windows)
           ;; The width changed: what is painted is no longer valid.
           (setf *bonk-preview-shown* :stale)))))

(defun bonk/preview-own-window-p (window)
  "Whether WINDOW is one of the two columns (preview or parent)."
  (and window
       (or (eq window (bonk/preview-window))
           (eq window (bonk/preview-parent-window)))))

(defun bonk/preview-stop-timer ()
  (when *bonk-preview-timer*
    (stop-timer *bonk-preview-timer*)
    (setf *bonk-preview-timer* nil)))

(defun bonk/preview-close ()
  "Turns the preview off and closes its column."
  (setf *bonk-preview-on* nil)
  (bonk/preview-stop-timer)
  (incf *bonk-preview-generation*)
  (setf *bonk-preview-shown* nil)
  (when (bonk/preview-own-window-p (current-window))
    (bonk/preview-leave-window))
  (when (bonk/preview-window)
    (bonk/preview-clear-image (bonk/preview-buffer))
    (delete-rightside-window))
  (bonk/preview-parent-close)
  (bonk/preview-compact-listing nil))

(defun bonk/preview-request (file)
  "Asks for the preview of FILE: the plan is made in another thread and is
painted when it comes back, if no other one has been asked for by then."
  (setf *bonk-preview-shown* (bonk/preview-key file))
  (let ((generation (incf *bonk-preview-generation*))
        (window (bonk/preview-window)))
    (cond ((null window))
          ((null file)
           (bonk/preview-paint '()))
          (t
           (let ((context (list :columns (window-width window)
                                :pixels (bonk/preview-pixels window)
                                :show-hidden (bonk/preview-show-hidden-p))))
             (when (bonk/preview-slow-p file)
               (bonk/preview-paint
                (list :header (bonk/preview-basename (bonk/preview-native file))
                      :lines (list (bonk/preview-note "loading…")))))
             (call-background-job
              (lambda () (bonk/preview-safe-plan file context))
              (lambda (plan)
                (when (= generation *bonk-preview-generation*)
                  (bonk/preview-paint plan)))))))))

(defun bonk/preview-current-file ()
  (lem/directory-mode/internal:current-file (current-point)))

(defun bonk/preview-fire ()
  "What runs when the cursor has been still for `*bonk-preview-delay*' ms."
  (setf *bonk-preview-timer* nil)
  (ignore-errors
   (when (and *bonk-preview-on*
              (bonk/preview-window)
              (bonk/preview-directory-buffer-p (current-buffer)))
     (bonk/preview-request (bonk/preview-current-file)))))

(defun bonk/preview-schedule ()
  (bonk/preview-stop-timer)
  (setf *bonk-preview-timer*
        (start-timer (make-idle-timer 'bonk/preview-fire :name "bonk-preview")
                     *bonk-preview-delay*)))

(defun bonk/preview-leave-window ()
  "Gives the focus back to the listing: the preview is not for entering."
  (switch-to-window
   (if (and *bonk-preview-listing-window*
            (not (deleted-window-p *bonk-preview-listing-window*)))
       *bonk-preview-listing-window*
       (first (window-list)))))

(defun bonk/preview-sync ()
  (cond ((active-prompt-window))        ; M-x and other prompts do not close it
        ((bonk/preview-own-window-p (current-window))
         (bonk/preview-leave-window))
        ((and *bonk-preview-on*
              (bonk/preview-directory-buffer-p (current-buffer)))
         (setf *bonk-preview-listing-window* (current-window))
         (bonk/preview-open-window)
         (bonk/preview-parent-sync)
         (unless (equal (bonk/preview-key (bonk/preview-current-file))
                        *bonk-preview-shown*)
           (bonk/preview-schedule)))
        (t
         (bonk/preview-close))))

(defun bonk/preview-after-command ()
  "Hook of `*post-command-hook*'.  With the preview off it does nothing."
  (when (or *bonk-preview-on* (bonk/preview-window) (bonk/preview-parent-window))
    (handler-case (bonk/preview-sync)
      (error (condition)
        (ignore-errors (bonk/preview-close))
        (message "Preview turned off by an error: ~A" condition)))))

(add-hook *post-command-hook* 'bonk/preview-after-command)

(defun bonk/preview-before-command ()
  "Hook of `*pre-command-hook*'.  filer (C-x d) uses the same window as the
parent column and cannot open if it is taken: before it runs, the preview
is closed."
  (when (bonk/preview-parent-window)
    (let ((command (this-command)))
      (when (some (lambda (name)
                    (and (find-class name nil) (typep command name)))
                  '(lem/filer::filer lem/filer::filer-directory
                    lem/filer::filer-at-directory))
        (ignore-errors (bonk/preview-close))))))

(add-hook *pre-command-hook* 'bonk/preview-before-command)

;;; ---------------------------------------------------------------------------
;;; Commands and keys
;;; ---------------------------------------------------------------------------
(defun bonk/preview-turn-on ()
  (unless (bonk/preview-directory-buffer-p (current-buffer))
    (editor-error "The preview is for directory buffers"))
  (when (and (frame-rightside-window (current-frame))
             (not (bonk/preview-window)))
    (editor-error "The right-side column is in use by something else"))
  (setf *bonk-preview-on* t)
  (setf *bonk-preview-listing-window* (current-window))
  (bonk/preview-open-window)
  (bonk/preview-compact-listing t)
  (bonk/preview-parent-sync)
  (bonk/preview-request (bonk/preview-current-file)))

(define-command bonk-preview-toggle () ()
  "Turns the preview of the file under the cursor on or off."
  (if *bonk-preview-on*
      (bonk/preview-close)
      (bonk/preview-turn-on)))

(define-command bonk-ranger () ()
  "Opens the directory of the current buffer with the preview on (ranger)."
  (find-file (buffer-directory))
  (bonk/preview-turn-on))

(defun bonk/preview-scroll (direction)
  "Scrolls the preview half a page: down if DIRECTION is 1, up if -1."
  (alexandria:when-let ((window (bonk/preview-window)))
    (let* ((view (window-view-point window))
           (half (max 1 (floor (window-height window) 2)))
           ;; Going down it stops when half a screen of text is left.
           (steps (if (plusp direction)
                      (min half (- (buffer-nlines (window-buffer window))
                                   (line-number-at-point view)
                                   half))
                      half)))
      (loop :repeat (max 0 steps)
            :while (line-offset view direction))
      (line-start view))
    (ignore-errors (bonk/preview-highlight (bonk/preview-buffer) window))
    (redraw-display)))

(define-command bonk-preview-scroll-down () ()
  "Scrolls the preview down half a page."
  (bonk/preview-scroll 1))

(define-command bonk-preview-scroll-up () ()
  "Scrolls the preview up half a page."
  (bonk/preview-scroll -1))

(let ((keymap lem/directory-mode/mode:*directory-mode-keymap*))
  (define-key keymap "i" 'bonk-preview-toggle)
  (define-key keymap "J" 'bonk-preview-scroll-down)
  (define-key keymap "K" 'bonk-preview-scroll-up))
