;;;; plan.lisp
;;;;
;;;; Making the plan of a file: looking at what it is and handing it to the right
;;;; kind of preview.  This runs in a separate thread: no buffer is touched here.
;;;; A plan is a plist:
;;;;   :header  the first line
;;;;   :lines   list of strings, of (STRING . ATTRIBUTE), or of
;;;;            (:entry PATHNAME NAME [CURRENT]) for a directory entry
;;;;   :mode    major mode whose highlighting is used (text only)
;;;;   :image   PNG file drawn under the header (SDL2 only)

(in-package :lem-user)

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
