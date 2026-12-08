# bonk-ranger: a ranger-inspired mode for Lem

I like how [ranger](https://github.com/ranger/ranger) and [yazi](https://github.com/sxyazi/yazi)
show you what's in a file before you open it, and I wanted that in
[Lem](https://github.com/lem-project/lem). So: put the cursor on an entry in a directory buffer
and a column on the right shows what's inside. A column on the left shows the parent directory.

![Moving through a project: a directory, C source, an image, an archive, a PDF, a sound](img/demo.gif)

It isn't a file manager. The listing in the middle is still Lem's own directory mode with all
its keys, and the preview just follows the cursor. It's plain Lisp you load from your init, and
nothing in Lem is patched.

Heads up: I didn't hand-write the Lisp. Claude Code wrote it from what I asked for, and I use it
and review it. Worth a read before you load it.

## What you get

![Three columns: parent directory, listing, preview](img/text.png)

| On a… | You see | Needs |
|---|---|---|
| directory | its entries | |
| text file | the first 64 KB, with syntax colours | |
| image (`png` `jpg` `gif` `webp` `svg` `bmp`) | the picture | `magick` |
| `pdf` | the first page | `pdftoppm`, `pdftotext` |
| `tar` and friends | the file list | `tar` |
| `zip` `jar` `7z` `rar` | the file list | `7z` or `zipinfo` |
| video or audio | what `ffprobe` says | `ffprobe` |
| other binary | what `file` says | `file` |

| An image | An archive |
|---|---|
| ![A PNG drawn in the preview](img/image.png) | ![The files inside a tar.gz](img/archive.png) |

| A PDF | A sound file |
|---|---|
| ![The first page of a PDF](img/pdf.png) | ![What ffprobe says about an ogg file](img/media.png) |

If one of those programs is missing, only that kind of preview is off, and the preview tells you
which program it wanted. Each one gets 3 seconds and runs in a separate thread, so a huge or
broken file doesn't freeze the editor. Thumbnails are cached in `~/.cache/lem-preview/`.

Text is coloured without turning the file's mode on, so moving over a `.c` or `.rs` file
doesn't wake up clangd or rust-analyzer.

## Keys

| Key | |
|---|---|
| `M-x bonk-ranger` (bind it) | open the current buffer's directory with the preview on |
| `i` | preview on or off, in any directory buffer |
| `J` / `K` | scroll the preview half a page |

Everything else is plain directory mode: `Return` to enter or open, `^` to go up. Opening a file
closes the columns.

## In a terminal

It works in the ncurses frontend too. Pictures become a line of text (format and size), and a
PDF shows its text.

```
inkwell/        │/tmp/projects/inkwell/src/      │main.c · 922 B · C
 📁assets/      │                                │#include <stdio.h>
 📁build/       │     240 ..                     │#include <stdlib.h>
 📁docs/        │     922 main.c                 │#include "render.h"
 📁src/         │     852 render.c               │
 📁tests/       │     310 render.h               │/* Reads a whole file into memory.  Returns NULL on error. *
 CHANGELOG.md   │                                │static char *slurp(const char *path, size_t *length)
 Makefile       │                                │{
 README.md      │                                │    FILE *f = fopen(path, "rb");
```

## Install

```sh
git clone https://github.com/sl33pii/bonk-ranger ~/.local/share/lem/extensions/bonk-ranger
```

and in `~/.config/lem/init.lisp`:

```lisp
(in-package :lem-user)
(load "~/.local/share/lem/extensions/bonk-ranger/bonk-preview.lisp")
(define-key *global-keymap* "C-c r" 'bonk-ranger)   ; I use SPC r
```

`bonk-preview.lisp` only loads the rest: the code is in `src/`, one file per part, and the top
of `bonk-preview.lisp` says what's in each.

You need a recent Lem built from source on SBCL, `timeout` from coreutils, and whichever of the
programs above you want. Pictures need the SDL2 frontend.

The names all start with `bonk` because that's the prefix of my own config.

## Settings

Variables in `src/settings.lisp`; set them after the `load`. The ones I'd actually touch:

| Variable | Default | |
|---|---|---|
| `*bonk-preview-width*` | `55/100` | how much of the screen the preview takes |
| `*bonk-preview-parent-width*` | `15/100` | same for the parent column; `nil` removes it |
| `*bonk-preview-delay*` | `150` | ms the cursor has to rest before a preview is made |
| `*bonk-preview-timeout*` | `3` | seconds an external program gets |
| `*bonk-preview-excluded-extensions*` | `("iso")` | never read these |

The two side columns hide dotfiles. To show them, add `(defvar *bonk-dired-show-hidden* t)` to
your init.

## Things to know

- It reaches into Lem internals that aren't exported (bits of `lem/directory-mode/internal`,
  `lem/buffer/internal`, `lem-sdl2` and `lem/filer`). A Lem update can break it. The list is at
  the top of `bonk-preview.lisp`.
- What kind of preview you get depends on the file name, not the contents. A PNG called
  `notes.txt` gets treated as text.
- It needs the right side window. If something else has it, `bonk-ranger` says so and does
  nothing. It also shares the left one with Lem's `filer`, so each closes the other.
- Markdown shows without colours.
- Video isn't played, only described.
- Tried on one Linux machine, in SDL2 and ncurses. Never on macOS or Windows, and not with
  `rar` or `7z` files.

The screenshots are the real SDL2 Lem browsing a made-up project; `demo/capture.sh` generates
the project and takes them.

## Licence

MIT. See [LICENSE](LICENSE).
