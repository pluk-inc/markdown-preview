DOCS=$(mktemp -d)
FILE="$DOCS/reload.md"
lines() {
    for i in $(seq 1 60); do echo "Paragraph $i of the $1 text."; echo; done
}
same_text() {
    for shown in "$1" "$2"; do
        part "$shown" 580x800+10+60 "$shown-text"
    done
    same "$1-text" "$2-text" "$3"
}
lines first >"$FILE"
if start "$FILE"; then
    shot reload-first 1
    lines second >"$FILE"
    shot reload-written 1
    changed reload-first reload-written "a file that is written again does not show"
    lines first >"$DOCS/new" && mv "$DOCS/new" "$FILE"
    shot reload-replaced 1
    same reload-first reload-replaced "a file that is replaced does not show"

    xdotool key Next
    sleep 0.6
    shot reload-away
    { echo "# New at the top"; echo; lines first; } >"$DOCS/new" && mv "$DOCS/new" "$FILE"
    shot reload-place 1
    same_text reload-away reload-place "the page loses its place when a line comes above it"
    xdotool key Home
    shot reload-place-top 1
    changed reload-first reload-place-top "a line that comes above the page does not show"

    { echo "[down](#end)"; echo; lines first; echo "# End"; } >"$FILE"
    xdotool key Home
    shot reload-pressed 1
    xdotool mousemove 70 88 mousedown 1
    { echo "[down](#end)"; echo; lines second; echo "# End"; } >"$FILE"
    for _ in $(seq 20); do
        shot reload-under
        [ "$(different reload-pressed reload-under)" = yes ] && break
    done
    changed reload-pressed reload-under "a file that changes during a press does not show"
    xdotool mousemove 71 88 mouseup 1
    shot reload-released 1
    same_text reload-under reload-released "a press from before the reload opens a link"
    click 70 88
    shot reload-followed 1
    changed reload-released reload-followed "the link does not open after the reload"

    rm "$FILE"
    shot reload-gone 1
    same_text reload-followed reload-gone "the page does not stay when its file goes away"
    lines third >"$FILE"
    shot reload-back 1
    changed reload-gone reload-back "a file that comes back does not show"

    mkdir "$DOCS/other" && lines fourth >"$DOCS/other/target"
    ln -s other/target "$DOCS/new" && mv -T "$DOCS/new" "$FILE"
    shot reload-link 1
    changed reload-back reload-link "a link in the place of the file does not show"
    lines fifth >"$DOCS/other/target"
    shot reload-target 1
    changed reload-link reload-target "a change of the target of a link does not show"
    stop
fi
if start "$DOCS/late.md"; then
    shot reload-failure 1
    lines first >"$DOCS/late.md"
    shot reload-late 1
    changed reload-failure reload-late "a file that comes later does not show"
    stop
fi
mkdir "$DOCS/elsewhere"
ln -s elsewhere/target.md "$DOCS/middle.md"
ln -s middle.md "$DOCS/dangling.md"
if start "$DOCS/dangling.md"; then
    shot reload-dangling 1
    lines first >"$DOCS/elsewhere/target.md"
    shot reload-target-late 1
    changed reload-dangling reload-target-late "the target of a link that comes later does not show"
    stop
fi
lines first >"$DOCS/closed.md"
chmod 000 "$DOCS/closed.md"
if [ "$(id -u)" = 0 ]; then
    CAPS=-dac_override,-dac_read_search
    printf '#!/bin/sh\nexec setpriv --bounding-set %s --inh-caps %s "%s" "$@"\n' "$CAPS" "$CAPS" "$APP" >"$DOCS/app"
    chmod +x "$DOCS/app"
    APP="$DOCS/app"
fi
if start "$DOCS/closed.md"; then
    shot reload-unreadable 1
    chmod 644 "$DOCS/closed.md"
    shot reload-readable 1
    changed reload-unreadable reload-readable "a file that the reader may read again does not show"
    stop
fi
