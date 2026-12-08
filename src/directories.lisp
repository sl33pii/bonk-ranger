;;;; directories.lisp
;;;;
;;;; The preview of a directory, and the plan of the parent column.

(in-package :lem-user)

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
