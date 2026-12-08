;;;; bonk-preview.lisp
;;;;
;;;; File preview for Lem's directory-mode, like ranger and yazi: with the
;;;; cursor on an entry, a column on the right shows its contents.
;;;; Load this file from your init.lisp, from wherever the repository is; to
;;;; turn it all off, remove that line.  See README.md for installation and
;;;; settings.
;;;;
;;;;   bonk-ranger  opens the current directory with the preview on (bind it
;;;;                to a key of your choice); on the left there is also a
;;;;                column with the parent directory
;;;;   i            turns it on or off
;;;;   J / K        scrolls the preview half a page
;;;;
;;;; The code is in src/, one file per part, loaded in this order (the system
;;;; is bonk-ranger.asd):
;;;;
;;;;   settings.lisp     what you may want to change, and the colours
;;;;   state.lisp        what the preview remembers; its buffers and windows
;;;;   util.lisp         names, sizes, kinds of file, cutting lines
;;;;   programs.lisp     previews made by an external program; the thumbnails
;;;;   text.lisp         the preview of a text file
;;;;   directories.lisp  the preview of a directory; the parent column's plan
;;;;   plan.lisp         which preview a file gets
;;;;   paint.lisp        painting a plan: lines, syntax colours, image
;;;;   parent.lisp       the parent directory column
;;;;   sync.lisp         windows, timer and hooks: following the cursor
;;;;   commands.lisp     the commands and their keys
;;;;
;;;; How it works: after each command (`*post-command-hook*') it looks at which
;;;; file is under the cursor.  If it changed, an idle timer is armed; when it
;;;; fires, a separate thread reads the file (or runs the external program)
;;;; and returns a "plan" (header, lines, image) that the editor thread
;;;; paints into the *preview* buffer.  The editor never waits for a file.
;;;;
;;;; Internal Lem symbols it uses (the ones that may break on an update):
;;;; lem/directory-mode/internal::insert-file-write-date and ::insert-icon,
;;;; lem/buffer/internal::tmlanguage, and lem-sdl2::char-width / ::char-height.

;; The sources are loaded as they are, without compiling them to files first:
;; a compiled copy would be shared by the SDL2 and the ncurses Lem (which do
;; not read the same code) and would outlive an update of Lem.
(let ((directory (uiop:pathname-directory-pathname
                  (or *load-truename* *default-pathname-defaults*))))
  (asdf:load-asd (merge-pathnames "bonk-ranger.asd" directory))
  (asdf:operate 'asdf:load-source-op "bonk-ranger"))
