#!/bin/sh
# Builds the throwaway tree the screenshots browse: a made-up project
# "inkwell" and three made-up neighbours, under the folder given (default
# /tmp/projects).  It refuses to touch a folder that already exists.
#
# Needs: ImageMagick (the images and the PDF), tar, ffmpeg (a short tone).
set -eu
root=${1:-/tmp/projects}
if [ -e "$root" ]; then
    echo "tree.sh: $root already exists, not touching it" >&2
    exit 1
fi
p=$root/inkwell
mkdir -p "$p/src" "$p/tests" "$p/docs" "$p/assets" "$p/build" \
         "$root/quill/src" "$root/ledger" "$root/sketches"

cat > "$p/README.md" <<'EOF'
# inkwell

A tiny Markdown-to-HTML converter, written as an exercise.

## Build

    make
    ./inkwell notes.md > notes.html

## What it handles

- headings (`#` to `###`)
- paragraphs and line breaks
- `*emphasis*` and `**strong**`
- fenced code blocks

Everything else is copied through unchanged.

## Layout

| Folder   | What is in it              |
|----------|----------------------------|
| `src/`   | the converter              |
| `tests/` | one test per feature       |
| `docs/`  | the guide, as a PDF        |
| `assets/`| logo and a sample sound    |
EOF

cat > "$p/src/main.c" <<'EOF'
#include <stdio.h>
#include <stdlib.h>
#include "render.h"

/* Reads a whole file into memory.  Returns NULL on error. */
static char *slurp(const char *path, size_t *length)
{
    FILE *f = fopen(path, "rb");
    if (!f)
        return NULL;
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    rewind(f);
    char *text = malloc(size + 1);
    if (text && fread(text, 1, size, f) == (size_t)size) {
        text[size] = '\0';
        *length = size;
    }
    fclose(f);
    return text;
}

int main(int argc, char **argv)
{
    if (argc != 2) {
        fprintf(stderr, "usage: %s FILE.md\n", argv[0]);
        return 2;
    }
    size_t length = 0;
    char *text = slurp(argv[1], &length);
    if (!text) {
        perror(argv[1]);
        return 1;
    }
    struct render_options options = { .smart_quotes = 1 };
    int status = render_html(stdout, text, length, &options);
    free(text);
    return status;
}
EOF

cat > "$p/src/render.h" <<'EOF'
#pragma once
#include <stddef.h>
#include <stdio.h>

struct render_options {
    int smart_quotes;   /* turn "a" into curly quotes */
    int hard_breaks;    /* every newline becomes <br> */
};

int render_html(FILE *out, const char *text, size_t length,
                const struct render_options *options);
EOF

cat > "$p/src/render.c" <<'EOF'
#include <string.h>
#include "render.h"

static int heading_level(const char *line)
{
    int level = 0;
    while (line[level] == '#' && level < 3)
        level++;
    return line[level] == ' ' ? level : 0;
}

int render_html(FILE *out, const char *text, size_t length,
                const struct render_options *options)
{
    (void)options;
    const char *end = text + length;
    while (text < end) {
        const char *newline = memchr(text, '\n', end - text);
        size_t n = newline ? (size_t)(newline - text) : (size_t)(end - text);
        int level = heading_level(text);
        if (level)
            fprintf(out, "<h%d>%.*s</h%d>\n", level, (int)(n - level - 1),
                    text + level + 1, level);
        else if (n)
            fprintf(out, "<p>%.*s</p>\n", (int)n, text);
        text += n + 1;
    }
    return 0;
}
EOF

cat > "$p/tests/test_headings.c" <<'EOF'
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "../src/render.h"

int main(void)
{
    char buffer[256] = {0};
    FILE *out = fmemopen(buffer, sizeof buffer, "w");
    render_html(out, "## Hello", 8, &(struct render_options){0});
    fclose(out);
    assert(strcmp(buffer, "<h2>Hello</h2>\n") == 0);
    puts("headings: ok");
    return 0;
}
EOF

printf 'CFLAGS = -Wall -Wextra -std=c11 -O2\n\ninkwell: src/main.c src/render.c src/render.h\n\t$(CC) $(CFLAGS) -o $@ src/main.c src/render.c\n\ntest: tests/test_headings.c src/render.c\n\t$(CC) $(CFLAGS) -o build/test_headings $^ && ./build/test_headings\n\nclean:\n\trm -f inkwell build/*\n' > "$p/Makefile"
printf 'inkwell\nbuild/\n*.o\n' > "$p/.gitignore"
printf '# Changes\n\n## 0.3.0\n\n- Fenced code blocks.\n- `--hard-breaks`.\n\n## 0.2.0\n\n- Emphasis and strong.\n\n## 0.1.0\n\n- Headings and paragraphs.\n' > "$p/CHANGELOG.md"

# Pictures: shapes on gradients, no text (no font needed).
magick -size 960x600 gradient:'#83a598-#d3869b' \
    -fill '#282828' -draw 'roundrectangle 300,140 660,460 40,40' \
    -fill '#fabd2f' -draw 'circle 480,300 480,200' \
    -fill '#282828' -draw 'polygon 455,240 455,360 545,300' "$p/assets/logo.png"
magick -size 800x500 plasma:'#458588-#b8bb26' -seed 7 "$p/assets/banner.jpg" 2>/dev/null \
    || magick -size 800x500 gradient:'#458588-#b8bb26' "$p/assets/banner.jpg"
# A one-page "guide": a title bar, grey bars for lines of text, the logo.
magick -size 620x877 xc:white \
    -fill '#458588' -draw 'rectangle 60,60 560,110' \
    -fill '#bdae93' \
    -draw 'rectangle 60,150 540,162' -draw 'rectangle 60,180 520,192' \
    -draw 'rectangle 60,210 545,222' -draw 'rectangle 60,240 400,252' \
    -draw 'rectangle 60,560 530,572' -draw 'rectangle 60,590 550,602' \
    -draw 'rectangle 60,620 470,632' -draw 'rectangle 60,650 520,662' \
    \( "$p/assets/logo.png" -resize 300x \) -geometry +160+300 -composite \
    "$p/docs/guide.pdf"
ffmpeg -loglevel error -f lavfi -i 'sine=frequency=440:duration=1.5' \
    -c:a libvorbis "$p/assets/chime.ogg" 2>/dev/null || true

# A release archive of the sources.
(cd "$root" && tar -czf "$p/inkwell-0.3.0.tar.gz" inkwell/src inkwell/README.md inkwell/Makefile)

# The neighbours, so that the parent column has something in it.
printf '# quill\n\nA note-taking tool.\n' > "$root/quill/README.md"
printf 'print("quill")\n' > "$root/quill/src/quill.py"
printf 'date,amount\n2026-01-01,10\n' > "$root/ledger/2026.csv"
printf 'Ideas for the next version.\n' > "$root/sketches/ideas.txt"
printf 'Remember to tag 0.3.0.\n' > "$root/todo.txt"
