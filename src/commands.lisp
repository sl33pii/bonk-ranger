;;;; commands.lisp
;;;;
;;;; The commands and their keys.

(in-package :lem-user)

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
