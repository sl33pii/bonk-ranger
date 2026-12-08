# bonk-ranger: a ranger-inspired mode for Lem

A file preview for the directory buffers of [Lem](https://github.com/lem-project/lem), in the
style of [ranger](https://github.com/ranger/ranger) and [yazi](https://github.com/sxyazi/yazi).
Put the cursor on an entry and a column on the right shows what is in it: the text of a file,
with colours, a picture, the contents of an archive or a directory. A column on the left shows
the parent directory, with the one you are in marked.

> **Written with AI.** This mode was designed and written with Claude Code (Anthropic's Claude),
> working from my brief and under my review; I did not hand-write the Lisp. It was tested on one
> machine (see [What was tested](#what-was-tested)). Read the code before you rely on it.

![Moving through a project: a directory, C source, an image, an archive, a PDF, a sound](img/demo.gif)

It is not a file manager. The listing in the middle is Lem's own directory mode, with all its
keys: the preview only follows its cursor. Nothing is patched in Lem.

## What it shows

![Three columns: parent directory, listing, preview](img/text.png)

- **Left, the parent directory.** The directory you are in is shown in reverse.
- **Middle, Lem's listing.** While the preview is open it loses its date column, so that it
  fits in what is left of the screen; it gets it back when the preview closes.
- **Right, the preview** of the entry under the cursor. The first line is the name, the size
  (for files) and what kind of thing it is.

What the preview shows depends on how the name ends:

| Entry | Preview | Program |
|---|---|---|
| a directory | its entries, up to 200 | |
| a text file | its first 64 KB, coloured with the syntax table of the mode Lem would open it in | |
| `png` `jpg` `jpeg` `bmp` `gif` `webp` `svg` | the picture (SDL2); its format and size in pixels (terminal) | `magick` |
| `pdf` | the first page as a picture (SDL2); the text of the first two pages (terminal) | `pdftoppm` / `pdftotext` |
| `tar` `tgz` `tar.gz` `txz` `tar.xz` `tar.zst` `tbz2` `tar.bz2` | the list of files | `tar -tf` |
| `zip` `jar` `7z` `rar` | the list of files | `7z l`, or `zipinfo -1` if there is no `7z` |
| `mp4` `mkv` `webm` `mov` `avi` `mp3` `flac` `ogg` `opus` `wav` `m4a` | what `ffprobe` says about it | `ffprobe` |
| anything else with a NUL byte in its first 8 KB | what `file -b` says about it | `file` |
| `iso` | only the name and size: it is never read | |
| an empty file, a FIFO, a socket, a device, a file you cannot read | one line saying so; nothing is opened | |
| a symbolic link | the preview of its target, with `→ target` in the first line | |

| An image | An archive |
|---|---|
| ![A PNG drawn in the preview](img/image.png) | ![The files inside a tar.gz](img/archive.png) |

| A PDF | A sound file |
|---|---|
| ![The first page of a PDF](img/pdf.png) | ![What ffprobe says about an ogg file](img/media.png) |

Every external program runs under `timeout` (3 seconds), without a shell, and in a separate
thread. If it takes longer the preview says `no preview: <program> took more than 3 s`; if it is
missing, the preview says which one is missing (except `tar`, which is assumed to be there, and
`file`, without which a binary shows only its first line). At
most 200 lines of its output are read.

Text lines are cut at 300 columns. The colours come from the regex (tmLanguage) highlighter of
the file's mode, applied without turning the mode on, so no mode hooks run and no language
server starts. Modes that use another kind of highlighter are shown without colours: Markdown is
one of them.

Pictures and PDF pages are turned into a PNG of the size of the column and kept in
`~/.cache/lem-preview/`, so the second time no program runs. Thumbnails older than 30 days
are deleted, once per Lem session.

## Keys

The file binds three keys in Lem's directory mode, and defines one command for you to bind:

| Key | Action |
|---|---|
| `bonk-ranger` (`M-x`, or a key you choose) | open the directory of the current buffer with the preview on |
| `i` | turn the preview on or off in a directory buffer |
| `J` / `K` | scroll the preview down or up half a page |

Everything else is Lem's directory mode: `Return` enters a directory or opens a file, `^` goes
up, `n` and `p` move, and so on. The preview follows into the new directory. Opening a file, or
switching to any buffer that is not a directory, closes the two columns. `M-x` and other prompts
leave them open, and moving the focus into one of the columns sends it back to the listing.

## It also runs in a terminal

The ncurses frontend gets the same three columns, with text instead of pictures (the lines are
cut at the right edge of the terminal):

```
  0: src/       │
inkwell/        │/tmp/projects/inkwell/src/      │main.c · 922 B · C
 📁assets/      │                                │#include <stdio.h>
 📁build/       │     240 ..                     │#include <stdlib.h>
 📁docs/        │     922 main.c                 │#include "render.h"
 📁src/         │     852 render.c               │
 📁tests/       │     310 render.h               │/* Reads a whole file into memory.  Returns NULL on error. *
 CHANGELOG.md   │                                │static char *slurp(const char *path, size_t *length)
 inkwell-0.3.0.t│                                │{
 Makefile       │                                │    FILE *f = fopen(path, "rb");
 README.md      │                                │    if (!f)
                │                                │        return NULL;
                │                                │    fseek(f, 0, SEEK_END);
                │                                │    long size = ftell(f);
                │                                │    rewind(f);
                │                                │    char *text = malloc(size + 1);
                │                                │    if (text && fread(text, 1, size, f) == (size_t)size) {
```

An image there is one line from `magick identify`:

```
inkwell/        │/tmp/projects/inkwell/assets/   │logo.png · 23k · image
 📁assets/      │                                │PNG, 960 x 600 px, 16 bits, sRGB
```

## Install

It is one file, `bonk-preview.lisp`, loaded from your Lem config.

1. Copy `bonk-preview.lisp` to `~/.config/lem/`.
2. In `~/.config/lem/init.lisp`:

   ```lisp
   (in-package :lem-user)
   (load (merge-pathnames "bonk-preview.lisp" (lem-home)))
   (define-key *global-keymap* "C-c r" 'bonk-ranger)   ; or any key you like
   ```

3. Restart Lem, open a file and press the key, or press `i` in any directory buffer.

Needs:

- A recent Lem built from source, on SBCL (it uses `sb-posix`).
- `timeout` from coreutils, and whichever of the programs in the table above you want previews
  for: ImageMagick 7 (`magick`), poppler-utils (`pdftoppm`, `pdftotext`), `tar`, `7z` or
  `zipinfo`, `ffprobe` (from FFmpeg) and `file`. A missing one only turns off its own kind of
  preview.
- The SDL2 frontend for pictures. The terminal frontend works without them.

Everything is named `bonk-preview…`, `bonk/preview-…` or `bonk-ranger` (`bonk` is the prefix of
my own config) and lives in the `lem-user` package. The left column uses the same side window as
Lem's `filer` (`C-x d`): opening `filer` closes the preview first, and `bonk-ranger` closes
`filer` if it is open.

## Settings

They are the variables at the top of the file. Set them after the `load`:

| Variable | Default | What it is |
|---|---|---|
| `*bonk-preview-delay*` | `150` | milliseconds the cursor must rest before the preview is made |
| `*bonk-preview-width*` | `55/100` | fraction of the screen width taken by the preview |
| `*bonk-preview-parent-width*` | `15/100` | fraction taken by the parent column; `nil` for no parent column |
| `*bonk-preview-max-bytes*` | `65536` | bytes read from a text file |
| `*bonk-preview-max-columns*` | `300` | text lines are cut at this many columns |
| `*bonk-preview-max-lines*` | `200` | entries of a directory, and lines of a program's output |
| `*bonk-preview-timeout*` | `3` | seconds an external program may run |
| `*bonk-preview-excluded-extensions*` | `("iso")` | extensions that are never read nor passed to a program |
| `*bonk-preview-compact-listing*` | `t` | hide the date column of the listing while the preview is open |
| `*bonk-preview-cache-directory*` | `~/.cache/lem-preview/` | where thumbnails are kept |
| `*bonk-preview-kinds*` | see the table above | which name endings get which kind of preview |

### Hidden files

Lem's directory mode always lists files whose names start with a dot. The two preview columns
hide them, unless a variable `*bonk-dired-show-hidden*` exists in `lem-user` and is not `nil`.
The file does not define it: it comes from my own config, where a key hides and shows dotfiles in
the listing too. If you want the columns to show them, add this before or after the `load`:

```lisp
(defvar *bonk-dired-show-hidden* t)
```

## How it works

After each command a `*post-command-hook*` looks at the entry under the cursor. If it changed,
an idle timer is armed (`*bonk-preview-delay*`); when it fires, a background job reads the file
or runs the external program and returns a "plan": the first line, the lines, and maybe a PNG.
The editor thread only paints that plan into a `*preview*` buffer in the right side window, so
the editor never waits for a file. Each request carries a number, and a plan that arrives after
a newer request is dropped. Each key restarts the timer, so running down a long listing makes
one preview, for the entry you stop on. The parent column works the same way, in a `*preview-parent*` buffer in the left side
window.

Pictures are drawn into the preview buffer with Lem's SDL2 graphics functions, centred under the
first line and shrunk if they do not fit.

## Limits, stated plainly

- **It uses unexported Lem symbols**, which can change in any Lem update:
  `lem/directory-mode/internal::insert-file-write-date` and `::insert-icon`,
  `lem/buffer/internal::tmlanguage`, `lem-sdl2::char-width` and `::char-height`, and the
  command classes `lem/filer::filer`, `::filer-directory` and `::filer-at-directory` (looked up
  with `find-class`, so they are skipped if they disappear). It also uses
  `*file-entry-inserters*`, `update-all-buffers` and `current-file`, which are exported, but from
  a package called `lem/directory-mode/internal`.
- **The kind of preview comes from the name**, not from the contents: a PNG called `notes.txt`
  is shown as text (or as binary), and a text file called `x.png` goes to `magick`.
- The preview needs the right side window of the frame. If something else is using it,
  `bonk-ranger` and `i` refuse with a message.
- Broken symbolic links have their own message in the code, but Lem's listing does not show
  them, so you will not see it there.
- Video is described by `ffprobe`, not shown.
- Only one frame: the columns belong to the current frame, and the file was not tried with
  several frames.

## What was tested

On one machine: a Fedora-based Linux (aarch64), Lem built from source in December 2026.

This English version, loaded alone in an otherwise empty Lem config:

- In the SDL2 frontend inside a headless Wayland compositor: a directory, a C file, a PNG, a
  `tar.gz`, a PDF and an `ogg` file (these screenshots).
- In the ncurses frontend driven through tmux: the same, plus a FIFO, a link to a directory, an
  empty file, a binary, an `iso`, a file without read permission, a `zip` (through `7z`), a
  100,000-line file scrolled with `J` and `K`, the hidden-files variable above, and `i` off and
  on again (the date column comes back).

Before that, while the interface was still in Spanish, I tested more cases in the terminal: a
50 MB log, a 5 MB single-line `.min.js`, broken UTF-8, an ELF binary, an unreadable directory, a
zip with 10,000 entries, `tar.zst`, a file named `.zip` that is not one, `mp3` and `mp4`, PDFs
with and without text, names with `[`, `*`, `?` and `-`, 300 `j` in a row (one preview), a slow
result not overwriting a newer one, the timeout message, window commands (`C-x o`, `C-x 1`,
`C-x 2`), resizing the terminal, a parent directory of 4,629 entries, and that previewing `.c`
and `.rs` files does not start clangd or rust-analyzer. In SDL2: PNG, a 24-megapixel JPG, WebP,
SVG and PDF. The strings were then translated, the code was checked to be otherwise unchanged
(the same tokens once comments and strings are removed), and the English version was run again
for these pictures.

Not tested: macOS and Windows, other Lisp implementations than SBCL, `rar` and `7z` archives,
several frames, and long daily use.

## About these screenshots

They are frames of the real SDL2 Lem, taken in a headless compositor by `demo/capture.sh`; the
terminal text comes from `demo/terminal.sh`. Both build a made-up project with `demo/tree.sh` in
`/tmp/projects` (the C files, the pictures, the PDF and the sound are generated there) and remove
it afterwards. The scene they play is `demo/scene.lisp`. Lem runs with an empty config and a
scratch `HOME`; only the theme and font are copied from your own settings if you have them.

## Licence

MIT. See [LICENSE](LICENSE).
