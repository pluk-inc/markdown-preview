choose() {
    gsettings --schemadir "$(dirname "$APP")" set sh.pluk.md-preview "$1" "$2"
}
look() {
    [ "$(convert "$SHOTS/$1.png" -format "%[hex:p{$2}]" info:)" = "$3" ] || fail "$4: $(convert "$SHOTS/$1.png" -format "%[hex:p{$2}]" info:)"
}
if start "$SAMPLES/full.md"; then
    shot settings-plain 1
    press ctrl+equal ctrl+equal
    shot settings-larger 1
    changed settings-plain settings-larger "Ctrl+= does not make the page larger"
    press ctrl+minus ctrl+minus ctrl+minus
    shot settings-smaller 1
    changed settings-plain settings-smaller "Ctrl+- does not make the page smaller"
    press ctrl+0
    shot settings-normal 1
    same settings-plain settings-normal "Ctrl+0 does not give the normal size"

    choose theme dusk
    shot settings-dusk 1.5
    look settings-dusk 860,500 0C3742 "the page does not have the color of the theme"
    choose theme calm
    shot settings-calm 1.5
    look settings-calm 860,500 FDF6E3 "the page does not have the color of the second theme"
    choose theme original
    shot settings-original 1.5
    same settings-plain settings-original "the first theme does not come back"
    choose appearance dark
    shot settings-dark 1.5
    changed settings-plain settings-dark "the dark look does not show"
    choose appearance system

    press Page_Down Page_Down
    shot settings-below 1
    press ctrl+equal ctrl+equal
    shot settings-below-larger 1
    changed settings-below settings-below-larger "the zoom does not change the middle of a page"
    press ctrl+0
    shot settings-below-normal 1.5
    same settings-below settings-below-normal "the zoom loses the place of the reader"

    press ctrl+comma
    shot settings-preferences 1
    changed settings-below-normal settings-preferences "there are no preferences"
    choose theme dusk
    press ctrl+w ctrl+comma
    shot settings-followed 1
    ink() {
        convert "$SHOTS/$1.png" -crop 14x24+645+414 +repage -colorspace Gray -format '%[fx:maxima-minima>0.2]' info:
    }
    [ "$(ink settings-preferences)" = 1 ] || fail "the preferences do not show the long name of the theme"
    [ "$(ink settings-followed)" = 0 ] || fail "the open preferences do not follow the settings"
    choose theme original
    press Escape
    shot settings-dialog-closed 1
    same settings-below-normal settings-dialog-closed "a shortcut goes through the open dialog"
    press ctrl+question
    shot settings-shortcuts 1
    press Escape
    xdotool windowsize --sync "$WINDOW" 700 700
    press 75
    stop
fi
if start "$SAMPLES/full.md"; then
    shot settings-again 1
    eval "$(xdotool getwindowgeometry --shell "$WINDOW")"
    [ "$WIDTH" = 700 ] && [ "$HEIGHT" = 700 ] || fail "the window has another size: $WIDTH $HEIGHT"
    [ "$(gsettings --schemadir "$(dirname "$APP")" get sh.pluk.md-preview outline)" = true ] || fail "the outline is not kept"
    stop
fi
