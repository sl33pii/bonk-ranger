;;;; settings.lisp
;;;;
;;;; The variables you may want to change (set them after loading the preview),
;;;; which extensions get which kind of preview, and the colours.

(in-package :lem-user)

(defvar *bonk-preview-delay* 150
  "Milliseconds of idle time before previewing (ranger-preview-delay).")

(defvar *bonk-preview-width* 55/100
  "Fraction of the screen width taken by the preview (ranger-width-preview).")

(defvar *bonk-preview-parent-width* 15/100
  "Fraction of the screen width taken by the parent directory column, to
the left of the listing.  With NIL there is no parent column.")

(defvar *bonk-preview-max-bytes* (* 64 1024)
  "Only this many bytes of a text file are read.")

(defvar *bonk-preview-max-columns* 300
  "Text lines are cut at this many columns.")

(defvar *bonk-preview-max-lines* 200
  "Maximum number of entries of a directory and of lines of an external program.")

(defvar *bonk-preview-timeout* 3
  "Seconds an external program is allowed to run.")

(defvar *bonk-preview-excluded-extensions* '("iso")
  "Extensions for which only the name and size are shown: they are neither
read nor passed to any program.")

(defvar *bonk-preview-compact-listing* t
  "If not NIL, the listing loses its date column while the preview is open,
so that it fits in what is left of the screen.")

(defvar *bonk-preview-cache-directory*
  (merge-pathnames ".cache/lem-preview/" (user-homedir-pathname))
  "Where the thumbnails of images and PDFs are kept.")

(defvar *bonk-preview-kinds*
  '((:image "png" "jpg" "jpeg" "bmp" "gif" "webp" "svg")
    (:pdf "pdf")
    (:tar "tar" "tgz" "tar.gz" "txz" "tar.xz" "tar.zst" "tbz2" "tar.bz2")
    (:archive "zip" "jar" "7z" "rar")
    (:media "mp4" "mkv" "webm" "mov" "avi" "mp3" "flac" "ogg" "opus" "wav" "m4a"))
  "Kind of preview by how the name ends.  Anything not listed here is
treated as text, or as binary if it has a NUL byte near the start.")

(define-attribute bonk-preview-header-attribute
  (t :foreground :base0D :bold t))

(define-attribute bonk-preview-note-attribute
  (t :foreground :base03))

(define-attribute bonk-preview-current-attribute
  (t :reverse t :bold t))
