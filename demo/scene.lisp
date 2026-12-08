(in-package :lem-user)
;; The scene of the screenshots: it browses the tree of tree.sh, starting from
;; inkwell/README.md, and saves one frame per kind of preview.

(defun entry (name)
  "Put the cursor on the line of NAME in the directory buffer and wait for the
preview to follow."
  (ev (lambda ()
        (let ((point (current-point)))
          (buffer-start point)
          (if (search-forward point name)
              (line-start point)
              (shot-log "no entry ~A" name)))))
  (sleep 0.3)
  ;; Two real key presses, so that the post-command hook runs as it would.
  (k "n") (k "p")
  (sleep 1)
  ;; The preview follows the cursor from an idle timer; in a driven session it
  ;; may wait for the next key, so ask for it directly as well.
  (ev (lambda () (bonk/preview-request (bonk/preview-current-file))))
  (sleep 3)
  (ev (lambda () (redraw-display)))
  (sleep 0.5))

(sleep 2)
(k "C-c r") (sleep 3)

(entry "src/") (shot "directory")
(entry "inkwell-0.3.0.tar.gz") (shot "archive")

(entry "src/") (k "Return") (sleep 2)
(entry "main.c") (shot "text")
(k "^") (sleep 2)

(entry "assets/") (k "Return") (sleep 2)
(entry "logo.png") (shot "image")
(entry "chime.ogg") (shot "media")
(k "^") (sleep 2)

(entry "docs/") (k "Return") (sleep 2)
(entry "guide.pdf") (shot "pdf")
