if start "$HERE/parts.md"; then
    shot parts-start 1.5
    [ "$(convert "$SHOTS/parts-start.png" -format '%[fx:abs(p{310,255}.r-p{310,225}.r)>0.02&&abs(p{305,300}.r-p{310,225}.r)<0.01]' info:)" = 1 ] || fail "no diagram"
    part parts-start 20x20+61+143 parts-open
    part parts-start 20x20+61+170 parts-done
    changed parts-open parts-done "an open task looks like one that is done"
    [ "$(convert "$SHOTS/parts-done.png" -format '%[fx:maxima.b-minima.r>0.4]' info:)" = 1 ] || fail "no check box for a task that is done"
    xdotool key End
    shot parts-end 1.5
    changed parts-start parts-end "End does not scroll"
    [ "$(convert "$SHOTS/parts-end.png" -crop 20x60+61+780 +repage -format '%[fx:maxima.b-minima.r>0.4]' info:)" = 1 ] || fail "no check box after a scroll"
    xdotool key Home
    sleep 1
    click 480 275 2
    shot parts-zoomed
    changed parts-start parts-zoomed "a double click does not zoom a diagram"
    xdotool mousemove 480 275 mousedown 1 mousemove 470 270 mousemove 440 260
    sleep 0.4
    xdotool mouseup 1
    shot parts-moved
    changed parts-zoomed parts-moved "a drag does not move a diagram"
    click 440 260 2
    shot parts-reset
    same parts-start parts-reset "a second double click does not reset a diagram"
    xdotool keydown ctrl click 5 keyup ctrl
    shot parts-smaller
    changed parts-start parts-smaller "Ctrl and the wheel do not zoom a diagram"
    part parts-start 300x60+60+80 parts-title
    part parts-smaller 300x60+60+80 parts-title-after
    same parts-title parts-title-after "Ctrl and the wheel scroll the page"

    click 250 378 2
    xdotool key ctrl+c
    sleep 0.3
    before=$(timeout 5 xclip -o -selection clipboard)
    xdotool keydown shift click --repeat 3 --delay 50 5 keyup shift
    sleep 0.8
    click 250 378 2
    xdotool key ctrl+c
    sleep 0.3
    after=$(timeout 5 xclip -o -selection clipboard)
    [ -n "$before" ] && [ -n "$after" ] && [ "$before" != "$after" ] || fail "wide code does not scroll: \"$before\" \"$after\""
    shot parts-wide 1.5
    xdotool click 5
    shot parts-down 1.5
    changed parts-wide parts-down "the wheel over wide code does not scroll the page"
    stop
fi
