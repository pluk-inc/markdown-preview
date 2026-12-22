#!/bin/bash
set -uo pipefail

APP="$(cd "${1:?usage: run.sh <folder of the app> <folder for the pictures>}" && pwd)/markdown-preview"
mkdir -p "${2:?usage: run.sh <folder of the app> <folder for the pictures>}"
SHOTS="$(cd "$2" && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
SAMPLES="$HERE/../../samples"
if [ -z "${INSIDE:-}" ]; then
    XDG_CONFIG_HOME=$(mktemp -d)
    export XDG_CONFIG_HOME GSETTINGS_BACKEND=keyfile ADW_DISABLE_PORTAL=1
    export INSIDE=1 GDK_BACKEND=x11 GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 GTK_A11Y=none
    exec xvfb-run -a -s "-screen 0 1000x900x24" dbus-run-session -- bash "$0" "$(dirname "$APP")" "$SHOTS"
fi

FAILURES=0
PID=
WINDOW=

fail() {
    echo "failed: $1"
    FAILURES=$((FAILURES + 1))
}

shot() {
    sleep "${2:-0.5}"
    rm -f "$SHOTS/$1.png"
    import -window root "$SHOTS/$1.png" || fail "no picture $1"
}

different() {
    compare -extract 900x880+0+0 -metric AE -fuzz 10% "$SHOTS/$1.png" "$SHOTS/$2.png" null: >/dev/null 2>"$SHOTS/compared"
    case $? in
        0) echo no ;;
        1) echo yes ;;
        *) cat "$SHOTS/compared" ;;
    esac
}

changed() {
    [ "$(different "$1" "$2")" = yes ] || fail "$3"
}

same() {
    [ "$(different "$1" "$2")" = no ] || fail "$3"
}

start() {
    "$APP" "$1" 2>"$SHOTS/log" &
    PID=$!
    WINDOW=$(timeout 20 xdotool search --sync --onlyvisible --name "^$(basename "$1")\$" | head -1)
    [ -n "$WINDOW" ] || { fail "no window for $1"; return 1; }
    xdotool windowmove "$WINDOW" 0 0 windowfocus --sync "$WINDOW"
}

stop() {
    eval "$(xdotool getwindowgeometry --shell "$WINDOW")"
    xdotool mousemove $((X + WIDTH - 27)) 27 click 1
    for _ in $(seq 30); do
        kill -0 "$PID" 2>/dev/null || break
        sleep 0.1
    done
    if kill "$PID" 2>/dev/null; then
        fail "the app did not end with its window"
    fi
    wait "$PID" || fail "the app ended with an error"
    if grep -E "CRITICAL|WARNING.*(Gtk|GLib|Gdk)|(Gtk|GLib|Gdk|Adwaita).*(WARNING|CRITICAL)" "$SHOTS/log"; then
        fail "GTK reported an error"
    fi
}

for part in "$HERE"/*.test.sh; do
    echo "$(basename "$part" .test.sh)"
    . "$part"
done
[ "$FAILURES" = 0 ] && echo "all passed"
exit "$((FAILURES > 0))"
