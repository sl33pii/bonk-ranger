#!/bin/sh
# The same scene as capture.sh, in the ncurses frontend: `lem-ncurses' runs in
# a private tmux server (its own socket, so your tmux sessions are not
# touched), and each frame is the text of the pane (`tmux capture-pane').
#
#   sh terminal.sh [OUTDIR]      frames go to OUTDIR/*.txt; without OUTDIR the
#                                text frame is printed
#
# SCENE=<file.lisp> runs another scene instead of scene.lisp.
#
# Like capture.sh it builds the tree with tree.sh, gives Lem an empty config
# and a scratch HOME, and removes everything at the end.  Point LEM at the
# real lem-ncurses binary if yours is a wrapper that uses $HOME.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
repo=$(dirname "$here")
lem=${LEM:-lem-ncurses}
root=${RANGER_DEMO_ROOT:-/tmp/projects}
work=$(mktemp -d)
out=${1:-$work/out}
sock=rangershot-$$
cleanup() {
    tmux -L "$sock" kill-server 2>/dev/null || true
    rm -rf "$work"
    [ -n "${made:-}" ] && rm -rf "$root"
}
trap cleanup EXIT
mkdir -p "$work/lemhome" "$work/home" "$out"
cp "$here/driver-init.lisp" "$work/lemhome/init.lisp"

sh "$here/tree.sh" "$root"
made=1

tmux -L "$sock" -f /dev/null new-session -d -x "${COLS:-110}" -y "${ROWS:-30}" \
    -c "$root/inkwell" \
    "env HOME='$work/home' LEM_HOME='$work/lemhome/' SHOT_SCRIPT='${SCENE:-$here/scene.lisp}' \
         SHOT_PANEL='$repo/bonk-preview.lisp' SHOT_OUT='$out/' SHOT_LOG='$work/driver.log' \
         timeout -s KILL 80 '$lem' README.md"
i=0
while [ "$i" -lt 85 ] && ! grep -q '^done' "$work/driver.log" 2>/dev/null; do
    sleep 1
    i=$((i + 1))
done
cat "$work/driver.log"
[ -n "${1:-}" ] || cat "$out/text.txt" 2>/dev/null || true
