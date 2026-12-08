;;;; util.lisp
;;;;
;;;; Small helpers for making plans: names, sizes, kinds of file, cutting and
;;;; wrapping lines.  They touch no buffer: safe in any thread.

(in-package :lem-user)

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

(defun bonk/preview-cut-line (line columns)
  "LINE without control characters and cut at COLUMNS columns."
  (let ((line (remove-if (lambda (character) (< (char-code character) 32))
                         (substitute #\space #\tab line))))
    (if (< columns (length line))
        (concatenate 'string (subseq line 0 (max 0 (1- columns))) "…")
        line)))
