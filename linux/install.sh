#!/bin/sh
set -eu

BUILT="${1:?usage: install.sh <output directory of build.sh> <prefix>}"
PREFIX="${2:?usage: install.sh <output directory of build.sh> <prefix>}"
HERE="$(cd "$(dirname "$0")" && pwd)"
ID=sh.pluk.md-preview
SHARE="$PREFIX/share"
install -Dm755 "$BUILT/markdown-preview" "$PREFIX/bin/markdown-preview"
install -Dm644 "$HERE/data/$ID.desktop" "$SHARE/applications/$ID.desktop"
install -Dm644 "$HERE/data/$ID.metainfo.xml" "$SHARE/metainfo/$ID.metainfo.xml"
install -Dm644 "$HERE/data/$ID.gschema.xml" "$SHARE/glib-2.0/schemas/$ID.gschema.xml"
install -Dm644 "$HERE/../docs/app-icon.png" "$SHARE/icons/hicolor/512x512/apps/$ID.png"
install -Dm644 -t "$SHARE/licenses/$ID" "$HERE/../LICENSE" "$HERE"/../markdown-core/pkg/ratex/licenses/*
install -Dm644 "$HERE/../markdown-core/pkg/md4c/LICENSE.md" "$SHARE/licenses/$ID/md4c-LICENSE.md"
install -Dm644 "$HERE/../markdown-core/extensions/syntax/LICENSE" "$SHARE/licenses/$ID/syntax-LICENSE"
install -Dm644 "$HERE/../markdown-core/pkg/diagram/LICENSE" "$SHARE/licenses/$ID/diagram-LICENSE"
install -Dm644 "$HERE/bindings/LICENSE.md" "$SHARE/licenses/$ID/bindings-LICENSE.md"
glib-compile-schemas --strict "$SHARE/glib-2.0/schemas"
