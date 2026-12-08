;;;; text.lisp
;;;;
;;;; The preview of a text file: the first bytes, cut into lines.

(in-package :lem-user)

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
