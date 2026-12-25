if start "$HERE/pointer.md"; then
    shot pointer-start 1
    click 112 152 2
    copied primary beta "a double click does not select a word"
    click 112 152 3
    copied primary "alpha beta gamma" "a triple click does not select the paragraph"
    xdotool mousemove 61 152 mousedown 1 mousemove 90 154 mousemove 97 152
    sleep 0.3
    xdotool mouseup 1 key ctrl+c
    sleep 0.3
    copied clipboard alpha "a drag and Ctrl+C do not copy the text"
    xdotool key ctrl+a ctrl+c
    sleep 0.3
    xclip -o -selection clipboard >"$SHOTS/all"
    [ "$(head -1 "$SHOTS/all")" = "# Pointer" ] && [ "$(tail -1 "$SHOTS/all")" = "[^1]: The text of the note." ] || fail "Select All does not select all"
    click 600 152
    shot pointer-plain
    same pointer-start pointer-plain "a click does not end the selection"

    click 120 303
    shot pointer-open 0.8
    changed pointer-plain pointer-open "a click does not open the alert"
    click 120 303
    shot pointer-closed 0.8
    same pointer-plain pointer-closed "a click does not close the alert"

    xdotool mousemove 112 246
    shot pointer-tooltip 1.5
    changed pointer-plain pointer-tooltip "a footnote has no tooltip"
    xdotool click 1
    shot pointer-note
    changed pointer-plain pointer-note "a footnote number goes nowhere"
    click 70 803
    shot pointer-return 0.8
    same pointer-plain pointer-return "the mark of a footnote does not go back"

    xdotool mousemove 66 152 mousedown 1 mousemove 100 500 mousemove 200 890
    shot pointer-past 1.5
    xdotool mouseup 1
    xclip -o -selection primary | grep -q "Paragraph 14 fills" || fail "a drag past the edge does not scroll"
    click 600 152
    xdotool key Home
    shot pointer-back 0.8
    same pointer-plain pointer-back "Home does not go back"

    click 90 200
    shot pointer-part 0.8
    changed pointer-plain pointer-part "a link to a heading goes nowhere"
    xdotool key Home
    sleep 0.6
    click 192 200 1 3
    shot pointer-menu
    click 222 257
    copied clipboard "$HERE/other.md#second" "the menu does not copy a link"
    shot pointer-kept
    same pointer-plain pointer-kept "the menu of a link selects text"
    click 112 152 1 3
    click 140 177
    copied clipboard beta "the menu does not copy the word under the pointer"
    click 600 152

    FIRST=$WINDOW
    click 192 200
    WINDOW=$(timeout 5 xdotool search --sync --onlyvisible --name '^other.md$' | head -1)
    if [ -n "$WINDOW" ]; then
        xdotool windowmove --sync "$WINDOW" 0 0 windowraise "$WINDOW" windowfocus --sync "$WINDOW"
        shot pointer-other 1
        xdotool key Home
        shot pointer-other-top 1
        changed pointer-other pointer-other-top "a link to a heading of a file opens its top"
        eval "$(xdotool getwindowgeometry --shell "$WINDOW")"
        click $((X + WIDTH - 27)) 27
    else
        fail "a link to a file opens no window"
    fi
    WINDOW=$FIRST
    xdotool windowraise "$WINDOW" windowfocus --sync "$WINDOW"
    stop
fi
