;;;; init.lisp of the Lem that capture.sh and terminal.sh run.  An otherwise
;;;; empty config: it loads bonk-preview.lisp from this repository, binds
;;;; `bonk-ranger' to C-c r, and runs scene.lisp in a thread.  The scene sends
;;;; keys with `send-event' and saves frames: PNGs with weston-screenshooter
;;;; in SDL2, text with `tmux capture-pane' in the terminal.
(in-package :lem-user)
(load (uiop:getenv "SHOT_PANEL"))
(define-key *global-keymap* "C-c r" 'bonk-ranger)

(defvar *shot-raw* (uiop:getenv "SHOT_RAW"))   ; where weston-screenshooter writes
(defvar *shot-out* (uiop:getenv "SHOT_OUT"))   ; where the named frames go
(defvar *shot-log* (uiop:getenv "SHOT_LOG"))

(defun shot-log (fmt &rest args)
  (with-open-file (o *shot-log* :direction :output :if-exists :append :if-does-not-exist :create)
    (apply #'format o fmt args)
    (terpri o)))

(defun k (spec)
  "Send the keys of SPEC (\"C-c r\", \"Return\") as if typed."
  (dolist (key (lem-core::parse-keyspec spec))
    (lem-core::send-event key)
    (sleep 0.05)))

(defun ev (thunk)
  "Run THUNK on the editor thread."
  (lem-core::send-event thunk))

(defun shot (name)
  (sleep 0.3)
  (cond ((uiop:getenv "TMUX")
         ;; Terminal: the text of the pane.
         (uiop:run-program '("tmux" "capture-pane" "-p")
                           :output (merge-pathnames (format nil "~A.txt" name) *shot-out*)
                           :if-output-exists :supersede :ignore-error-status t)
         (shot-log "shot ~A" name))
        (t
         (dolist (f (uiop:directory-files *shot-raw* "*.png")) (delete-file f))
         (uiop:run-program '("weston-screenshooter") :directory *shot-raw* :ignore-error-status t)
         (let ((f (first (uiop:directory-files *shot-raw* "*.png"))))
           (cond (f (uiop:copy-file f (merge-pathnames (format nil "~A.png" name) *shot-out*))
                    (delete-file f)
                    (shot-log "shot ~A" name))
                 (t (shot-log "NO SHOT ~A" name)))))))

(let ((script (uiop:getenv "SHOT_SCRIPT")))
  (when script
    (bt2:make-thread
     (lambda ()
       (sleep 4)
       (handler-case (load script) (error (e) (shot-log "ERROR ~A" e)))
       (shot-log "done ~A" script))
     :name "shot-driver")))
