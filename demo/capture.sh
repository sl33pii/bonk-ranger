#!/bin/sh
# Retakes the screenshots of the README (img/*.png) and img/demo.gif.
#
# It builds a made-up project with tree.sh (in /tmp/projects, or in
# $RANGER_DEMO_ROOT; removed at the end), and runs the real SDL2 `lem' on it
# inside a private `weston --backend=headless': nothing appears on your
# screen and your own Lem windows are not touched.  Lem gets an empty config
# (driver-init.lisp) and a scratch HOME, so your config, history and thumbnail
# cache are not used either.  driver-init.lisp sends the keys of scene.lisp and
# saves the frames.  Lem ignores SIGTERM, so the run ends with
# `timeout -s KILL': the "Killed" line is expected.
#
#   sh capture.sh
#
# Because HOME changes, point LEM at the real Lem binary if your `lem' is a
# wrapper script that finds it through $HOME.
#
# Needs: lem (SDL2), weston with weston-screenshooter, ImageMagick, ffmpeg,
# tar, poppler-utils (pdftoppm).
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(dirname "$here")
img=$repo/img
lem=${LEM:-lem}
root=${RANGER_DEMO_ROOT:-/tmp/projects}
work=$(mktemp -d)
cleanup() { rm -rf "$work"; [ -n "${made:-}" ] && rm -rf "$root"; }
trap cleanup EXIT
mkdir -p "$work/lemhome" "$work/home" "$work/raw" "$img"
cp "$here/driver-init.lisp" "$work/lemhome/init.lisp"
# Theme and font, if you have them set.
[ -f "$HOME/.config/lem/settings.sexp" ] && cp "$HOME/.config/lem/settings.sexp" "$work/lemhome/"

sh "$here/tree.sh" "$root"
made=1

sock=wl-rangershot-$$
weston --backend=headless --socket="$sock" --shell=kiosk --debug --renderer=pixman \
    --width="${SHOT_W:-2240}" --height="${SHOT_H:-1260}" --idle-time=0 >"$work/weston.log" 2>&1 &
wpid=$!
sleep 1.5
(cd "$root/inkwell" && env -u DISPLAY WAYLAND_DISPLAY="$sock" SDL_VIDEODRIVER=wayland \
    HOME="$work/home" LEM_HOME="$work/lemhome/" \
    SHOT_SCRIPT="$here/scene.lisp" SHOT_PANEL="$repo/bonk-preview.lisp" \
    SHOT_RAW="$work/raw/" SHOT_OUT="$img/" SHOT_LOG="$work/driver.log" \
    timeout -s KILL 80 "$lem" README.md >"$work/lem.log" 2>&1) || true
kill "$wpid" 2>/dev/null || true
wait "$wpid" 2>/dev/null || true
cat "$work/driver.log"

# The GIF: the frames in order, at half size.
i=0
for f in directory text image archive pdf media; do
    [ -f "$img/$f.png" ] || continue
    i=$((i + 1))
    magick "$img/$f.png" -resize 50% "$work/f$i.png"
done
[ "$i" -gt 0 ] && ffmpeg -y -loglevel error -framerate 0.6 -i "$work/f%d.png" \
    -vf "split[a][b];[a]palettegen=max_colors=64[p];[b][p]paletteuse=dither=none" \
    -loop 0 "$img/demo.gif"
