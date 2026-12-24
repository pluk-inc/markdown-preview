DOCS=$(mktemp -d)
for name in one two three; do
    { echo "# Document $name"; echo; seq -f "$name line %g" 1 80 | sed 'G'; echo "## Last part"; } >"$DOCS/$name.md"
done
windows() {
    [ "$(xdotool search --onlyvisible --name '\.md$' | wc -l)" = "$1" ] || fail "$2"
}
if start "$DOCS/one.md"; then
    shot tabs-single 1
    "$APP" "$DOCS/two.md" "$DOCS/three.md"
    titled three.md "files that are opened later are no tabs"
    windows 1 "files that are opened later have windows of their own"
    shot tabs-three 1
    changed tabs-single tabs-three "there is no tab bar"

    press ctrl+Tab
    titled one.md "Ctrl+Tab does not go to the next tab"
    press ctrl+End
    shot tabs-end 1
    press ctrl+Page_Down
    titled two.md "Ctrl+Page Down does not go to the next tab"
    press ctrl+Page_Up
    shot tabs-back 1
    same tabs-end tabs-back "a tab loses its place while another one shows"
    press ctrl+Home
    shot tabs-home 1
    titled one.md "Ctrl+Home changes the tab"
    changed tabs-back tabs-home "Ctrl+Home does not go to the top"

    "$APP" "$DOCS/two.md"
    titled two.md "a file that is open does not come to the front"
    press ctrl+w
    titled three.md "Ctrl+W does not close the tab"
    "$APP" "$DOCS/two.md"
    titled two.md "a file does not open again after its tab closed"
    ln -s one.md "$DOCS/link.md"
    "$APP" "$DOCS/link.md"
    titled one.md "a link to a file that is open opens it again"
    press ctrl+Page_Down ctrl+Page_Down
    titled two.md "the tabs are in another order"
    sed -i 's/line/LINE/' "$DOCS/one.md"
    press ctrl+w ctrl+w
    titled one.md "the last tab does not show"
    sleep 1
    press ctrl+a ctrl+c
    timeout 5 xclip -o -selection clipboard | grep -q "one LINE 1$" || fail "a file that changed behind another tab does not show"
    stop
fi
cp "$DOCS/one.md" "$DOCS/unseen.md"
echo "[there](unseen.md#last-part)" >"$DOCS/linking.md"
"$APP" "$DOCS/unseen.md" "$DOCS/linking.md" 2>"$LOG" &
PID=$!
WINDOW=$(timeout 20 xdotool search --sync --onlyvisible --name '^linking.md$' | head -1)
xdotool windowmove "$WINDOW" 0 0 windowfocus --sync "$WINDOW"
sleep 1
click 80 130
titled unseen.md "a link does not go to a tab that is open"
shot tabs-unseen 1
press Home
shot tabs-unseen-top 1
changed tabs-unseen tabs-unseen-top "a link to a heading of a tab that did not show opens its top"
stop
mkdir "$DOCS/a" "$DOCS/b"
echo "text of a" >"$DOCS/a/doc.md"
echo "text of b" >"$DOCS/b/doc.md"
ln -s a "$DOCS/current"
if start "$DOCS/current/doc.md"; then
    "$APP" "$DOCS/two.md"
    titled two.md "a second file does not open"
    ln -sfn b "$DOCS/current"
    "$APP" "$DOCS/a/doc.md"
    titled doc.md "the file of the first folder does not open"
    press ctrl+a ctrl+c
    copied clipboard "text of a" "a folder link that moved shows the file of the other folder"
    stop
fi
convert -size 100x60 xc:red "$DOCS/a/figure.png"
convert -size 100x60 xc:blue "$DOCS/b/figure.png"
for name in a b; do echo "![](figure.png)" >"$DOCS/$name/figure.md"; done
ln -sfn a "$DOCS/current"
if start "$DOCS/current/figure.md"; then
    shot tabs-figure 1
    "$APP" "$DOCS/two.md"
    titled two.md "a file does not open beside a picture"
    ln -sfn b "$DOCS/current"
    press ctrl+Page_Up
    titled figure.md "the tab of the picture does not show"
    shot tabs-figure-moved 1.5
    [ "$(convert "$SHOTS/tabs-figure.png" -format "%[hex:p{100,110}]" info:)" = FF0000 ] || fail "the picture does not show"
    [ "$(convert "$SHOTS/tabs-figure-moved.png" -format "%[hex:p{100,150}]" info:)" = 0000FF ] || fail "a folder link that moved keeps the old picture"
    stop
fi
printf '[in](closed.md#inside)\n\n> [!NOTE]-\n> ## Inside\n>\n> The text of the note.\n' >"$DOCS/closed.md"
if start "$DOCS/closed.md"; then
    shot tabs-folded 1
    click 65 88
    shot tabs-unfolded 1
    changed tabs-folded tabs-unfolded "a link to a heading in a closed alert does not open it"
    stop
fi
echo "[there](two.md)" >>"$DOCS/three.md"
if start "$DOCS/one.md"; then
    "$APP" "$DOCS/three.md"
    titled three.md "a second file does not open"
    press ctrl+End
    shot tabs-before-move 1
    click 700 70 1 3
    shot tabs-menu 0.5
    press m
    MOVED=$(timeout 5 xdotool search --sync --onlyvisible --name '^three.md$' | head -1)
    titled one.md "the tab stays in its window"
    [ -n "$MOVED" ] && [ "$MOVED" != "$WINDOW" ] || fail "the tab has no window of its own"
    SOURCE=$WINDOW WINDOW=$MOVED
    xdotool windowmove "$WINDOW" 0 0 windowraise "$WINDOW" windowfocus --sync "$WINDOW"
    shot tabs-moved 1
    press End
    shot tabs-moved-end 1
    same tabs-moved tabs-moved-end "a tab loses its place when it moves"
    click 78 804
    titled two.md "a link in a tab that moved does not open in its new window"
    WINDOW=$SOURCE
    titled one.md "a link in a tab that moved opens in the old window"
    xdotool windowmove "$WINDOW" 0 0 windowraise "$WINDOW" windowfocus --sync "$WINDOW"
    press ctrl+w
    WINDOW=$MOVED
    xdotool windowfocus --sync "$WINDOW"
    stop
fi
