color() {
    convert "$SHOTS/$1.png" -format "%[hex:p{$2}]" info:
}

if start "$HERE/pictures.md"; then
    shot pictures-start 1.5
    [ "$(color pictures-start 100,180)" = FF0000 ] || fail "no picture of a PNG file"
    [ "$(color pictures-start 273,166)" = 0000FF ] || fail "no picture of an SVG file"
    [ "$(color pictures-start 90,315)" = 00FF00 ] || fail "no picture of a data address"
    [ "$(convert "$SHOTS/pictures-start.png" -format '%[fx:p{110,390}.b>0.9&&p{110,390}.r<0.1&&p{110,450}.r>0.9&&p{110,450}.b<0.1&&p{180,390}.r>0.9]' info:)" = 1 ] || fail "a photo is not turned as its file says"
    seen=
    for i in $(seq 12); do
        shot pictures-moving 0.1
        seen="$seen $(color pictures-moving 100,250)"
    done
    [[ "$seen" == *00FFFF* && "$seen" == *FF00FF* ]] || fail "an animated GIF does not move:$seen"
    sleep 1
    for i in $(seq 10); do
        xdotool windowsize "$WINDOW" $((940 - i * 30)) 860
        sleep 0.05
    done
    shot pictures-narrow 0.6
    [ "$(color pictures-narrow 90,180)" = FF0000 ] || fail "a resize loses a picture"
    stop
fi
