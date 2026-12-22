PORT=18473
export MARKDOWN_PREVIEW_TEST_WEB=1
python3 -u "$HERE/web.py" $PORT "$HERE/pictures" >"$LOG.web" 2>&1 &
SERVER=$!
sleep 1
if start "$HERE/web.md"; then
    shot web-start 2
    [ "$(convert "$SHOTS/web-start.png" -format '%[hex:p{100,180}]' info:)" = FF0000 ] || fail "no picture of the web"
    [ "$(convert "$SHOTS/web-start.png" -format '%[hex:p{120,260}]' info:)" = 0000FF ] || fail "no drawing of the web"
    [ "$(convert "$SHOTS/web-start.png" -format '%[hex:p{100,360}]' info:)" = FF0000 ] || fail "a redirect is not followed"
    grep -q "leak.png" "$LOG.web" && fail "a redirect to plain http is followed"
    for path in large.png endless.png refused.png moved.png; do
        sent=$(sed -n "s|^sent /$path ||p" "$LOG.web" | sort -n | tail -1)
        [ -n "$sent" ] || fail "$path was not asked, or did not stop"
        [ "${sent:-0}" -lt 60000000 ] || fail "$path: $sent bytes were taken"
    done
    [ "$(grep -c "GET /red.png HTTP" "$LOG.web")" = 1 ] || fail "a picture of the web is loaded again"
    stop
fi
kill "$SERVER"
wait "$SERVER" 2>/dev/null
