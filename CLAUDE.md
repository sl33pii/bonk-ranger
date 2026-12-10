# bonk-ranger

Lem extension (Common Lisp) that adds ranger/yazi-style columns to Lem's
directory buffer: the parent directory on the left and a preview of the entry
under the cursor on the right (text with syntax colours, images, first page of
a PDF, archive listings, media info).

## Layout

`bonk-preview.lisp` is what users load. Its header comment is the map of the
project (commands, what each `src/` file does, how it works, and every
internal Lem symbol it relies on); read it first and keep it current.

`bonk-ranger.asd` loads `src/` in order (`:serial t`): settings, state, util,
programs, text, directories, plan, paint, parent, sync, commands.

## Running and checking

No test suite. Try changes in a real Lem built from source on SBCL:

```lisp
(load "~/path/to/bonk-ranger/bonk-preview.lisp")   ; again after each change
```

Check both the SDL2 frontend (images) and ncurses. Sources are loaded with
`load-source-op` on purpose, without compiling to files: a fasl would be
shared by both frontends and outlive a Lem update. `lem` and `alexandria` are
not `:depends-on` because a Lem binary cannot load them again.

## How it works

After each command (`*post-command-hook*`) it checks which file is under the
cursor. If it changed, an idle timer is armed; when it fires, a separate
thread reads the file or runs an external program and returns a "plan"
(header, lines, image) that the editor thread paints into `*preview*`. The
editor never waits for a file.

- Code that builds plans (`programs`, `text`, `directories`, `plan`) runs off
  the editor thread: no buffer or window access there.
- External programs (`magick`, `pdftoppm`, `pdftotext`, `tar`, `7z`/`zipinfo`,
  `ffprobe`, `file`) are optional and run under `timeout` (3 s). A missing one
  disables only that preview and says which program it wanted.
- The kind of preview comes from the file name, not its contents.
- Text is coloured without enabling the file's mode, so no LSP server starts.
  Only the first 64 KB is read.
- Thumbnails are cached in `~/.cache/lem-preview/`.
- It needs the right side window and shares the left one with Lem's `filer`.

## Style

Every file starts with a `;;;;` header saying what it holds. Names are
prefixed `bonk` (the author's config prefix). README.md is the user guide,
first person; its preview table lists what each file type needs, keep it in
sync. `dotfiles` pins this repo at a commit in its `install.sh`.
