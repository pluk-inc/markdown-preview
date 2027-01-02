#!/bin/sh
set -eu

api="https://api.github.com/repos/pluk-inc/markdown-preview/releases?per_page=100"
config="${REX_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/rex/init.lua}"
plugins="$(dirname "$config")/plugins"
plugin="$plugins/markdown-preview"
line='require("plugins.markdown-preview").setup{}'
backup="$config.before-markdown-preview"

fail() {
    echo "$1" >&2
    exit 1
}

rex_program() {
    if command -v rex >/dev/null 2>&1; then
        command -v rex
    elif [ -n "${REX_BIN_DIR:-}" ] && [ -x "$REX_BIN_DIR/rex" ]; then
        echo "$REX_BIN_DIR/rex"
    fi
}

reload() {
    rex="$(rex_program)"
    if [ -n "$rex" ] && "$rex" config reload >/dev/null 2>&1; then
        "$rex" api call server.plugin_restart '{"name":"markdown"}' >/dev/null 2>&1 || true
    else
        echo "Run this to load the change: rex config reload"
    fi
}

add_line() {
    if [ -f "$config" ] && grep -v '^[[:space:]]*--' "$config" | grep -q 'plugins\.markdown-preview'; then
        return
    fi
    if [ -f "$config" ] && grep -v '^[[:space:]]*--' "$config" | grep -q 'markdown-rex'; then
        echo "$config already starts markdown-rex in its own way, so it is not changed."
        echo "To use this copy, put this line in place of that part: $line"
        return
    fi
    if [ ! -f "$config" ]; then
        printf '%s\n' "$line" > "$config"
        echo "Made $config"
        return
    fi
    rex="$(rex_program)"
    if [ -z "$rex" ] || ! REX_CONFIG="$config" "$rex" config check >/dev/null 2>&1; then
        echo "$config is not changed, because Rex cannot check it now. Put this line in it: $line"
        return
    fi
    cp "$config" "$backup"
    printf '\n%s\n' "$line" >> "$config"
    if ! REX_CONFIG="$config" "$rex" config check >/dev/null 2>&1; then
        cat "$backup" > "$config"
        fail "Rex does not load $config with the new line at its end, so it is as it was. Put this line in it yourself: $line"
    fi
    echo "Added one line to $config. The file as it was: $backup"
}

uninstall() {
    if [ -f "$config" ] && grep -vxF "$line" "$config" | grep -v '^[[:space:]]*--' | grep -q 'plugins\.markdown-preview'; then
        fail "Nothing is removed yet. Take the part with plugins.markdown-preview out of $config, then run this again."
    fi
    if [ -f "$config" ] && grep -qxF "$line" "$config"; then
        rest="$(mktemp)"
        grep -vxF "$line" "$config" > "$rest" || true
        cat "$rest" > "$config"
        rm -f "$rest"
    fi
    rm -rf "$plugin"
    reload
    echo "Markdown Preview for Rex is removed."
}

install_plugin() {
    [ "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ] || fail "The plugin needs macOS 15 or later."
    page=1
    url=
    while [ -z "$url" ]; do
        list="$(curl -fsSL "$api&page=$page")" || fail "GitHub did not answer. Try again in a few minutes."
        printf '%s' "$list" | grep -q '"url"' || break
        url="$(printf '%s' "$list" | grep -o 'https://[^"]*/download/rex-v[^"]*/markdown-rex-[^"]*-macos\.tar\.gz' | head -n 1)" || true
        page=$((page + 1))
    done
    [ -n "$url" ] || fail "There is no release of the plugin yet."

    mkdir -p "$plugins"
    work="$(mktemp -d "$plugins/.markdown-preview.XXXXXX")"
    trap 'rm -rf "$work"' EXIT
    archive="${url##*/}"
    echo "Downloading $archive"
    curl -fL --progress-bar -o "$work/$archive" "$url" || fail "The download failed."
    curl -fsSL -o "$work/SHA256SUMS" "${url%/*}/SHA256SUMS" || fail "The download failed."
    (cd "$work" && shasum -a 256 -c SHA256SUMS >/dev/null 2>&1) || fail "The download does not match its checksum."
    mkdir "$work/new"
    tar -xzf "$work/$archive" -C "$work/new" --strip-components 1 || fail "The download is not complete."
    [ -x "$work/new/bin/markdown-rex" ] && [ -f "$work/new/init.lua" ] || fail "The download is not complete."

    [ ! -e "$plugin" ] || mv "$plugin" "$work/old"
    mv "$work/new" "$plugin"
    add_line
    reload
    echo "Markdown Preview for Rex is installed. In the command palette of Rex, choose Open Markdown File."
    echo "It needs Rex Server 1.1 or later."
}

main() {
    [ "$(uname -s)" = Darwin ] || fail "The plugin is for macOS only."
    if [ "${1:-}" = --uninstall ]; then uninstall; else install_plugin; fi
}

main "$@"
