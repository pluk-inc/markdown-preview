F9=75
DOCS=$(mktemp -d)
marked() {
    [ "$(convert "$SHOTS/$1.png" -format '%[fx:p{225,'"$2"'}.r<p{225,700}.r]' info:)" = 1 ] || fail "$3"
}
for part in one two three four five six; do
    echo "# Part $part"; echo; seq -f "$part line %g" 1 20 | sed 'G'; echo "### Below $part"; echo; seq -f "$part more %g" 1 20 | sed 'G'
done >"$DOCS/parts.md"
echo "No heading here." >"$DOCS/plain.md"
if start "$DOCS/parts.md"; then
    shot outline-none 1
    press $F9
    shot outline-open 1
    changed outline-none outline-open "F9 does not show the outline"
    click 120 194
    shot outline-chosen 1
    marked outline-open 79 "the first heading is not marked"
    part outline-open 600x700+300+100 outline-page
    part outline-chosen 600x700+300+100 outline-page-chosen
    changed outline-page outline-page-chosen "a click on a heading does not move the page"
    marked outline-chosen 192 "a click on a heading does not mark it"
    press Tab
    click 600 500
    press Next
    press Next
    shot outline-followed 1
    marked outline-followed 229 "the outline does not follow the page"

    echo "# Added part" >>"$DOCS/parts.md"
    shot outline-added 1
    changed outline-followed outline-added "a new heading does not show"
    "$APP" "$DOCS/plain.md"
    titled plain.md "the second file does not open"
    shot outline-plain 1
    press ctrl+w
    shot outline-again 1
    same outline-added outline-again "the outline of a tab does not come back"

    xdotool mousemove 120 384
    shot outline-hover 0.6
    xdotool mousemove 600 500
    shot outline-hovered 0.6
    same outline-again outline-hovered "the pointer marks another heading"

    xdotool windowsize --sync "$WINDOW" 500 880
    shot outline-narrow 1
    press $F9
    shot outline-over 1
    changed outline-narrow outline-over "a narrow window does not show the outline over the page"
    click 120 80
    shot outline-closed 1
    [ "$(convert "$SHOTS/outline-over.png" -format "%[hex:p{100,700}]" info:)" != FFFFFF ] || fail "the outline has the color of the page"
    [ "$(convert "$SHOTS/outline-closed.png" -format "%[hex:p{100,700}]" info:)" = FFFFFF ] || fail "the outline stays over the page after a click"
    xdotool windowsize --sync "$WINDOW" 940 860
    shot outline-wide 1
    marked outline-wide 79 "the outline does not come back in a wide window"
    press $F9
    xdotool windowsize --sync "$WINDOW" 500 880
    sleep 0.6
    xdotool windowsize --sync "$WINDOW" 940 860
    shot outline-left 1
    [ "$(color outline-left 100,700)" = FFFFFF ] || fail "the outline opens by itself"
    stop
fi
drag() {
    xdotool mousemove "$1" 500 mousedown 1
    for step in 1 2 3 4 5; do
        xdotool mousemove $(($1 + ($2 - $1) * step / 5)) 500
        sleep 0.05
    done
    xdotool mouseup 1
    sleep 0.4
}
if start "$DOCS/parts.md"; then
    shot outline-before 1
    press $F9
    drag 248 348
    [ "$(setting sidebar-width)" = 340 ] || fail "a drag does not make the outline wider: $(setting sidebar-width)"
    xdotool mousemove 600 500
    shot outline-dragged 1
    [ "$(color outline-dragged 335,700)" != FFFFFF ] || fail "the outline does not follow the drag"
    [ "$(color outline-dragged 355,700)" = FFFFFF ] || fail "the outline is wider than the drag"
    drag 348 800
    [ "$(setting sidebar-width)" = 400 ] || fail "the outline has no largest width: $(setting sidebar-width)"
    drag 408 20
    [ "$(setting sidebar-width)" = 180 ] || fail "the outline has no smallest width: $(setting sidebar-width)"
    drag 188 308
    stop
fi
if start "$DOCS/parts.md"; then
    shot outline-kept 1
    [ "$(color outline-kept 290,700)" != FFFFFF ] || fail "the width of the outline is not kept"
    press $F9
    stop
fi
