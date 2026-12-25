#!/bin/bash
set -uo pipefail

APP="$(cd "${1:?usage: run.sh <folder of the app> <folder for the pictures>}" && pwd)/markdown-preview"
mkdir -p "${2:?usage: run.sh <folder of the app> <folder for the pictures>}"
SHOTS="$(cd "$2" && pwd)"
HERE="$(cd "$(dirname "$0")" && pwd)"
SAMPLES="$HERE/../../samples"
if [ -z "${PART:-}" ]; then
    export GDK_BACKEND=x11 GSK_RENDERER=cairo LIBGL_ALWAYS_SOFTWARE=1 GTK_A11Y=none
    export GSETTINGS_BACKEND=keyfile ADW_DISABLE_PORTAL=1
    PIDS=()
    trap 'kill "${PIDS[@]}" 2>/dev/null; exit 1' INT TERM
    for part in "$HERE"/*.test.sh; do
        name=$(basename "$part" .test.sh)
        PART="$part" XDG_CONFIG_HOME=$(mktemp -d) xvfb-run -a -s "-screen 0 1000x900x24" \
            dbus-run-session -- bash "$0" "$(dirname "$APP")" "$SHOTS" >"$SHOTS/$name.txt" 2>&1 &
        PIDS+=($!)
        sleep 0.3
    done
    FAILED=0
    for pid in "${PIDS[@]}"; do
        wait "$pid" || FAILED=1
    done
    for part in "$HERE"/*.test.sh; do
        name=$(basename "$part" .test.sh)
        echo "$name"
        cat "$SHOTS/$name.txt"
    done
    [ "$FAILED" = 0 ] && echo "all passed"
    exit "$FAILED"
fi

mkdir -p "$XDG_CONFIG_HOME/gtk-4.0"
printf "[Settings]\ngtk-cursor-blink=0\n" >"$XDG_CONFIG_HOME/gtk-4.0/settings.ini"
LOG="$SHOTS/$(basename "$PART" .test.sh).log"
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
    compare -extract 900x880+0+0 -metric AE -fuzz 10% "$SHOTS/$1.png" "$SHOTS/$2.png" null: >/dev/null 2>"$LOG.compared"
    case $? in
        0) echo no ;;
        1) echo yes ;;
        *) cat "$LOG.compared" ;;
    esac
}

part() {
    convert "$SHOTS/$1.png" -crop "$2" +repage "$SHOTS/$3.png"
}

color() {
    convert "$SHOTS/$1.png" -format "%[hex:p{$2}]" info:
}

setting() {
    gsettings --schemadir "$(dirname "$APP")" get sh.pluk.md-preview "$1"
}

changed() {
    [ "$(different "$1" "$2")" = yes ] || fail "$3"
}

same() {
    [ "$(different "$1" "$2")" = no ] || fail "$3"
}

copied() {
    got=$(timeout 5 xclip -o -selection "$1")
    [ "$got" = "$2" ] || fail "$3: \"$got\""
}

click() {
    xdotool mousemove "$1" "$2"
    sleep 0.1
    xdotool click --repeat "${3:-1}" --delay 60 "${4:-1}"
    sleep 0.4
}

titled() {
    for _ in $(seq 30); do
        [ "$(xdotool getwindowname "$WINDOW")" = "$1" ] && return
        sleep 0.1
    done
    fail "$2: \"$(xdotool getwindowname "$WINDOW")\""
}

press() {
    xdotool key "$@"
    sleep 0.6
}

start() {
    "$APP" "$1" 2>"$LOG" &
    PID=$!
    WINDOW=$(timeout 20 xdotool search --sync --onlyvisible --name "^$(basename "$1")\$" | head -1)
    if [ -z "$WINDOW" ]; then
        fail "no window for $1"
        kill "$PID" 2>/dev/null
        wait "$PID"
        return 1
    fi
    if ! xdotool windowmove "$WINDOW" 0 0 windowfocus --sync "$WINDOW"; then
        fail "the window of $1 went away"
        kill "$PID" 2>/dev/null
        wait "$PID"
        return 1
    fi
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
    if grep -E "CRITICAL|WARNING.*(Gtk|GLib|Gdk)|(Gtk|GLib|Gdk|Adwaita).*(WARNING|CRITICAL)" "$LOG"; then
        fail "GTK reported an error"
    fi
}

. "$PART"
exit "$((FAILURES > 0))"
