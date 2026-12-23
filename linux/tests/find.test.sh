DOCS=$(mktemp -d)
FILE="$DOCS/find.md"
{ echo "# Find"; echo; echo "The first **needle** is here."; echo; seq -f "line %g" 1 60 | sed 'G'; echo "The second Needle is here."; echo; seq -f "more %g" 1 60 | sed 'G'; echo "- the last needle"; } >"$FILE"
arrived() {
    for shown in "$1" "$2"; do
        part "$shown" 800x740+40+110 "$shown-page"
    done
    changed "$1-page" "$2-page" "$3: the page does not move"
    [ "$(convert "$SHOTS/$2-page.png" -fuzz 10% -fill black +opaque "#FFC000" -format "%[fx:mean>0]" info:)" = 1 ] || fail "$3: the match does not show"
}
if start "$FILE"; then
    shot find-none 1
    press ctrl+f
    xdotool type needle
    shot find-first 1
    arrived find-none find-first "Ctrl+F does not find"
    press Return
    shot find-second 1
    arrived find-first find-second "Enter does not go to the next match"
    press shift+Return
    shot find-back 1
    same find-first find-back "Shift+Enter does not go back"
    press ctrl+shift+g
    shot find-last 1
    arrived find-back find-last "Shift+Ctrl+G does not go to the last match"
    echo "- one more needle" >>"$FILE"
    shot find-more 1
    for shown in last more; do
        part find-$shown 80x24+650+67 find-$shown-count
    done
    changed find-last-count find-more-count "a new match does not count"
    xdotool type x
    shot find-nothing 1
    part find-nothing 80x24+650+67 find-nothing-count
    changed find-more-count find-nothing-count "a text that is not there has matches"
    press BackSpace
    press Escape
    shot find-closed 1
    press Home
    shot find-top 1
    same find-none find-top "Escape does not end Find"
    click 103 153 2
    press ctrl+f
    shot find-selected 1
    [ "$(xdotool key ctrl+a ctrl+c; sleep 0.3; timeout 5 xclip -o -selection clipboard)" = first ] || fail "Find does not take the selected text"
    press Escape
    xdotool windowsize --sync "$WINDOW" 500 880
    sleep 0.6
    press 75
    press ctrl+f
    xdotool type needle
    [ "$(xdotool key ctrl+a ctrl+c; sleep 0.3; timeout 5 xclip -o -selection clipboard)" = needle ] || fail "Find below the outline does not get the keys"
    shot find-uncovered 1
    stop
fi
WIDE="$DOCS/wide.md"
LONG=$(printf 'x%.0s' $(seq 220))
printf '# Wide\n\n```\n%s needle %s\n```\n' "$LONG" "$LONG" >"$WIDE"
if start "$WIDE"; then
    press ctrl+f
    xdotool type needle
    shot find-wide 1
    click 300 210 4 7
    shot find-wide-moved 1
    [ "$(convert "$SHOTS/find-wide-moved.png" -crop 830x20+60+200 +repage -fuzz 10% -fill black +opaque "#FFC000" -format "%[fx:mean>0]" info:)" = 1 ] || fail "a scroll after Find starts at another place"
    stop
fi
LATE="$DOCS/late.md"
if start "$LATE"; then
    press ctrl+f
    xdotool type needle
    shot find-early 1
    echo "a needle" >"$LATE"
    shot find-late 1.5
    changed find-early find-late "a file that comes later does not show"
    stop
fi
