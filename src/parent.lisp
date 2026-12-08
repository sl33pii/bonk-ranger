;;;; parent.lisp
;;;;
;;;; The parent directory column (left side window).

(in-package :lem-user)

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
