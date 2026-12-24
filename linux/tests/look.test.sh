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
DOCS=$(mktemp -d)
echo "# [████████](https://example.com)" >"$DOCS/link.md"
echo "mdpage > .md-link-color { color: #ff0000; } mdpage:hover > .md-link-color { color: #00ff00; }" >"$XDG_CONFIG_HOME/gtk-4.0/gtk.css"
if start "$DOCS/link.md"; then
    xdotool mousemove 400 20
    shot look-css 1.5
    xdotool mousemove 400 600
    shot look-css-later 1.5
    [ "$(color look-css 150,95)" = FF0000 ] || fail "a link does not have the color of gtk.css: $(color look-css 150,95)"
    [ "$(color look-css-later 150,95)" = 00FF00 ] || fail "a change of only the link color does not show: $(color look-css-later 150,95)"
    stop
fi
rm "$XDG_CONFIG_HOME/gtk-4.0/gtk.css"
