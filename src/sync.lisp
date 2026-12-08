;;;; sync.lisp
;;;;
;;;; What makes the preview follow the cursor: the windows, the idle timer and
;;;; the hooks that run before and after each command.

(in-package :lem-user)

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
