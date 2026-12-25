if start "$SAMPLES/full.md"; then
    shot scroll-start 1
    xdotool key Next
    shot scroll-page
    changed scroll-start scroll-page "Page Down does not scroll"
    xdotool key Prior
    shot scroll-back 1
    same scroll-start scroll-back "Page Up does not go back"
    xdotool mousemove 400 400 click --repeat 3 --delay 30 5
    shot scroll-wheel 1.5
    changed scroll-back scroll-wheel "the wheel does not scroll"
    xdotool key End
    shot scroll-end 1.5
    xdotool key Down
    shot scroll-past 1.5
    same scroll-end scroll-past "End does not go to the end"
    xdotool key Home
    shot scroll-home 1.5
    xdotool key Up
    shot scroll-top 1.5
    same scroll-home scroll-top "Home does not go to the top"
    for _ in $(seq 12); do
        xdotool key Down
        sleep 0.4
    done
    shot scroll-slow-keys 1.5
    press Home
    sleep 1
    xdotool key --delay 25 $(yes Down | head -12)
    shot scroll-fast-keys 1.5
    same scroll-slow-keys scroll-fast-keys "a key that repeats loses a part of its steps"
    changed scroll-top scroll-fast-keys "Down does not scroll"
    press Home
    sleep 1
    for i in $(seq 20); do
        xdotool windowsize "$WINDOW" $((940 - i * 12)) $((860 - i * 8))
    done
    shot scroll-narrow
    [ "$(convert "$SHOTS/scroll-narrow.png" -crop 500x500+60+60 +repage -format '%[fx:minima<0.4&&mean>0.7&&mean<0.99]' info:)" = 1 ] || fail "a narrow page shows no text"
    [ "$(convert "$SHOTS/scroll-narrow.png" -crop 12x560+672+80 +repage -format '%[fx:standard_deviation<0.02]' info:)" = 1 ] || fail "a narrow page has text in its margin"
    xdotool windowsize --sync "$WINDOW" 940 860
    shot scroll-wide
    same scroll-top scroll-wide "the page is another one after a resize"
    stop
fi
