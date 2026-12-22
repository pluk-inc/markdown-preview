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
    for i in $(seq 20); do
        xdotool windowsize "$WINDOW" $((940 - i * 12)) $((860 - i * 8))
    done
    shot scroll-narrow
    xdotool windowsize --sync "$WINDOW" 940 860
    shot scroll-wide
    same scroll-top scroll-wide "the page is another one after a resize"
    stop
fi
