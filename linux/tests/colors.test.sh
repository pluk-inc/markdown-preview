FOLDER="$XDG_CONFIG_HOME/markdown-preview"
theme() {
    gsettings --schemadir "$(dirname "$APP")" set sh.pluk.md-preview theme "$1"
}
page_is() {
    [ "$(color "$1" 860,500)" = "$2" ] || fail "$3: $(color "$1" 860,500)"
}
if start "$SAMPLES/full.md"; then
    shot colors-none 1.5
    theme original
    shot colors-original 1.5
    same colors-none colors-original "a system with no color file has other colors"
    theme system
    press ctrl+comma
    mkdir -p "$FOLDER"
    printf 'background = #123456\nforeground = #ffeedd\n' >"$FOLDER/colors"
    sleep 6
    press Escape
    shot colors-late 1
    page_is colors-late 123456 "a color file that comes while the preferences are open does not show"
    printf 'background = #fedcba\nforeground = #112233\n' >"$FOLDER/next"
    mv "$FOLDER/next" "$FOLDER/colors"
    shot colors-changed 1.5
    page_is colors-changed FEDCBA "a change of the color file does not show at once"
    rm "$FOLDER/colors"
    shot colors-gone 1.5
    same colors-none colors-gone "the colors stay when the file is gone"
    mkdir "$FOLDER/palettes"
    printf 'background = #123456\nforeground = #ffeedd\n' >"$FOLDER/palettes/one"
    ln -s palettes/one "$FOLDER/colors"
    shot colors-link 1.5
    page_is colors-link 123456 "a link to a color file does not show"
    sleep 2
    printf 'background = #fedcba\nforeground = #112233\n' >"$FOLDER/palettes/one"
    shot colors-link-changed 1.5
    page_is colors-link-changed FEDCBA "a change of the target of a link does not show"
    mkdir -p "$FOLDER/far/deep"
    ln -s far/deep "$FOLDER/alias"
    printf 'background = #654321\nforeground = #ffeedd\n' >"$FOLDER/far/two"
    ln -s alias/../two "$FOLDER/middle"
    ln -sfn middle "$FOLDER/colors"
    shot colors-chain 3
    page_is colors-chain 654321 "a link to a link does not show"
    printf 'background = #abcdef\nforeground = #112233\n' >"$FOLDER/far/two"
    shot colors-chain-end 1.5
    page_is colors-chain-end ABCDEF "a change at the end of two links does not show"
    ln -sfn palettes/one "$FOLDER/middle"
    shot colors-chain-middle 3
    page_is colors-chain-middle FEDCBA "a change of a link in the middle does not show"
    mkdir "$FOLDER/night"
    printf 'background = #654321\nforeground = #ffeedd\n' >"$FOLDER/night/one"
    ln -s palettes "$FOLDER/current"
    ln -sfn current/one "$FOLDER/colors"
    sleep 3
    ln -sfn night "$FOLDER/current"
    press ctrl+n
    xdotool windowraise "$WINDOW" windowfocus --sync "$WINDOW"
    shot colors-folder 1.5
    page_is colors-folder 654321 "a folder link that moved keeps the old colors when the window becomes active"
    press ctrl+q
    wait "$PID" || fail "the app ended with an error"
fi
