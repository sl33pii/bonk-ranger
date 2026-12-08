;;;; paint.lisp
;;;;
;;;; Painting a plan into the *preview* buffer (editor thread): the lines, the
;;;; syntax colours and the image.

(in-package :lem-user)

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
