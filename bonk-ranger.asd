;;;; Needs lem and alexandria, which the running Lem already has.
;;;; They are not listed as :depends-on because a Lem binary cannot load them
;;;; again: load bonk-preview.lisp from your init.lisp instead of this system.

(defsystem "bonk-ranger"
  :description "File preview for Lem's directory mode, like ranger and yazi."
  :license "MIT"
  :pathname "src"
  :serial t
  :components ((:file "settings")
               (:file "state")
               (:file "util")
               (:file "programs")
               (:file "text")
               (:file "directories")
               (:file "plan")
               (:file "paint")
               (:file "parent")
               (:file "sync")
               (:file "commands")))
