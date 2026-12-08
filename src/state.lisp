;;;; state.lisp
;;;;
;;;; What the preview remembers between one command and the next, and its two
;;;; buffers and side windows: the preview on the right, the parent directory on
;;;; the left.

(in-package :lem-user)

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
