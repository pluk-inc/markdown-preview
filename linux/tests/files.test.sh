F9=75
DOCS=$(mktemp -d)
mkdir -p "$DOCS/top/alpha/inner" "$DOCS/top/empty"
echo "# Above" >"$DOCS/above.md"
echo "# Deep" >"$DOCS/top/alpha/inner/deep.md"
echo "# Two" >"$DOCS/top/file2.md"
echo "# Ten" >"$DOCS/top/file10.md"
echo "text" >"$DOCS/top/note.txt"
echo "# Hidden" >"$DOCS/top/.hidden.md"
row() {
    click 130 $((71 + ($1 - 1) * 30))
}
if start "$DOCS/top/file2.md"; then
    press $F9
    shot files-outline 1
    click 180 835
    shot files-open 1
    changed files-outline files-open "the switch does not show the files"
    [ "$(setting sidebar)" = "'files'" ] || fail "the pane is not kept: $(setting sidebar)"
    row 4
    titled file10.md "folders are not first, or file10 is not after file2"
    row 1
    shot files-folder 1
    changed files-open files-folder "a click on a folder does not open it"
    row 2
    row 3
    titled deep.md "a file in a folder does not open"
    shot files-deep 1
    row 1
    shot files-closed 1
    changed files-deep files-closed "a click on an open folder does not close it"
    row 3
    titled file2.md "a file that is open does not come to the front"

    shot files-before 1
    echo "# New" >"$DOCS/top/file1.md"
    shot files-new 1
    changed files-before files-new "a new file does not show"
    rm "$DOCS/top/file1.md"
    shot files-gone 1
    same files-before files-gone "a file that is gone still shows"

    click 25 24
    shot files-up 1
    changed files-gone files-up "the button does not go to the folder above"
    stop
fi
if start "$DOCS/top/alpha/inner/deep.md"; then
    shot files-kept 1
    click 25 24
    shot files-above 1
    changed files-kept files-above "the folder above does not show"
    click 60 835
    shot files-back 1
    [ "$(setting sidebar)" = "'outline'" ] || fail "the switch does not go back: $(setting sidebar)"
    press $F9
    stop
fi
