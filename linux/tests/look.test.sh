if start "$SAMPLES/full.md"; then
    shot look-light 1
    gsettings set org.gnome.desktop.interface color-scheme prefer-dark
    shot look-dark 1.5
    changed look-light look-dark "the page does not follow the dark look"
    [ "$(convert "$SHOTS/look-dark.png" -format '%[fx:p{860,500}.intensity<0.3]' info:)" = 1 ] || fail "the page is not dark"
    gsettings set org.gnome.desktop.interface color-scheme default
    shot look-again 1.5
    same look-light look-again "the page does not go back to the light look"
    stop
fi
