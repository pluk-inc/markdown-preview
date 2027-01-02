#!/bin/sh
set -eu

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
line='require("plugins.markdown-preview").setup{}'
config="$work/home/.config/rex/init.lua"
plugin="$work/home/.config/rex/plugins/markdown-preview"

fail() {
    echo "plugins/rex/install.sh: $1" >&2
    exit 1
}

pack() {
    rm -rf "$work/pack"
    mkdir -p "$work/pack/markdown-rex-9.9.9-macos/bin"
    printf '#!/bin/sh\necho %s\n' "$1" > "$work/pack/markdown-rex-9.9.9-macos/bin/markdown-rex"
    chmod +x "$work/pack/markdown-rex-9.9.9-macos/bin/markdown-rex"
    cp "$here/init.lua" "$work/pack/markdown-rex-9.9.9-macos/"
    tar -czf "$work/markdown-rex-9.9.9-macos.tar.gz" -C "$work/pack" markdown-rex-9.9.9-macos
    (cd "$work" && shasum -a 256 markdown-rex-9.9.9-macos.tar.gz > SHA256SUMS)
}

install() {
    env -u REX_CONFIG -u REX_BIN_DIR -u XDG_CONFIG_HOME HOME="$work/home" FILES="$work" \
        PATH="$work/bin:/usr/bin:/bin:/usr/sbin:/sbin" sh "$here/install.sh" "$@" > "$work/out" 2>&1
}

mkdir -p "$work/bin" "$work/home/dotfiles" "$work/home/.config/rex"
cat > "$work/bin/curl" <<'STUB'
#!/bin/sh
out= last=
for word; do
    [ "$last" != -o ] || out="$word"
    last="$word"
done
case "$last" in
    *api.github.com*"&page=1") printf '{"url":"https://host/download/v9.9.9/Markdown-Preview.dmg"}' ;;
    *api.github.com*"&page=2") [ -e "$FILES/none" ] || printf '{"url":"https://host/download/rex-v9.9.9/markdown-rex-9.9.9-macos.tar.gz"},{"url":"https://host/download/rex-v9.9.8/markdown-rex-9.9.8-macos.tar.gz"}' ;;
    *api.github.com*) echo '[]' ;;
    *) cp "$FILES/${last##*/}" "$out" ;;
esac
STUB
cat > "$work/bin/rex" <<'STUB'
#!/bin/sh
echo "$*" >> "$FILES/rex.log"
[ "$1 $2" != "config check" ] || ! grep -q '^return' "$REX_CONFIG" || [ "$(tail -n 1 "$REX_CONFIG")" = "return {}" ]
STUB
chmod +x "$work/bin/curl" "$work/bin/rex"

touch "$work/none"
if install; then fail "an install without a release"; fi
grep -q "There is no release" "$work/out" || fail "no word of the missing release"
rm "$work/none"

pack one
install || fail "no install: $(cat "$work/out")"
[ "$(cat "$config")" = "$line" ] || fail "no new init.lua"
[ "$("$plugin/bin/markdown-rex")" = one ] || fail "no program"
grep -q '^config reload$' "$work/rex.log" || fail "no reload"

pack two
install || fail "no update"
[ "$("$plugin/bin/markdown-rex")" = two ] || fail "the program is the old one"
[ "$(grep -c markdown-preview "$config")" = 1 ] || fail "the line is there two times"
[ "$(ls -A "$(dirname "$plugin")")" = markdown-preview ] || fail "files are left"

echo bad > "$work/SHA256SUMS"
if install; then fail "a wrong checksum is taken"; fi
[ "$("$plugin/bin/markdown-rex")" = two ] || fail "a wrong checksum took the old program"
pack two

printf 'rex.bind("a", "b")' > "$work/home/dotfiles/init.lua"
rm "$config"
ln -s "$work/home/dotfiles/init.lua" "$config"
install || fail "no install in a linked file"
[ -L "$config" ] || fail "the link is gone"
printf 'rex.bind("a", "b")\n%s\n' "$line" | cmp -s - "$work/home/dotfiles/init.lua" || fail "a wrong line"
[ "$(cat "$config.before-markdown-preview")" = 'rex.bind("a", "b")' ] || fail "no copy"
install --uninstall || fail "no uninstall"
[ ! -e "$plugin" ] && [ -L "$config" ] && ! grep -q markdown-preview "$config" || fail "not removed"

install || fail "no second install"
printf 'require("plugins.markdown-preview").setup{\n  key = "ctrl+b>m",\n}\n' > "$config"
if install --uninstall; then fail "an own setup is not told"; fi
[ -x "$plugin/bin/markdown-rex" ] || fail "the program of an own setup is gone"

printf 'return {}\n' > "$config"
if install; then fail "a file that Rex refuses is kept"; fi
[ "$(cat "$config")" = "return {}" ] || fail "the file is not as it was"

mv "$work/bin/rex" "$work/rex"
install || fail "no install without rex"
[ "$(cat "$config")" = "return {}" ] || fail "a file is changed without a check"
grep -qF "$line" "$work/out" || fail "the line is not told"
mv "$work/rex" "$work/bin/rex"

printf 'command = { "/x/markdown-rex", "--rex-plugin" }\n' > "$config"
install || fail "no install beside an own plugin"
[ "$(wc -l < "$config" | tr -d ' ')" = 1 ] || fail "the plugin is declared two times"
echo "plugins/rex/install.sh: ok"
