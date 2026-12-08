;;;; programs.lisp
;;;;
;;;; The previews that need an external program: images, PDFs, archives, video
;;;; and audio, and what `file' says of a binary.  Each program runs behind
;;;; `timeout'; thumbnails are cached.

(in-package :lem-user)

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
