#!/bin/sh
# Runs the Markdown core tests without a window, some packages in parallel.
# On macOS the library build needs Xcode's Metal compiler. Only the picture
# replacement test uses a GPU and skips if none is available.
#
#   markdown-core/test.sh [package ...]
set -eu

SRC="$(cd "$(dirname "$0")" && pwd)"
PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
MATH="$SRC/pkg/ratex/lib"
case "$(uname) $(uname -m)" in
    "Linux aarch64") MATH="$MATH/linux_arm64" ;;
    "Linux x86_64") MATH="$MATH/linux_amd64" ;;
esac

if [ "${1:-}" = --package ]; then
    LOG="$WORK/$(echo "$2" | tr / -).log"
    ALL=
    if [ "$2" = pkg/diagram ]; then
        ALL=-all-packages
    fi
    if [ "$2" = extensions/syntax ]; then
        ALL=-o:speed
    fi
    if [ "$2" = src/text ]; then
        ALL=-keep-executable
    fi
    # With debug information: the layout then checks its records after
    # each layout call (layout/check.odin).
    if odin test "$SRC/$2" $ALL -out:"$WORK/$(echo "$2" | tr / -)-tests" -debug \
        -extra-linker-flags:"-L$WORK -L$MATH" > "$LOG" 2>&1; then
        echo "$2: $(grep Finished "$LOG")"
        if [ "$2" != src/text ] || [ "$(uname)" != Darwin ]; then
            exit 0
        fi
        DUTCH="mdcore-text-tests-$$"
        mv "$WORK/src-text-tests" "$WORK/$DUTCH"
        trap 'defaults delete "$DUTCH" 2>/dev/null || true; rm -f "$HOME/Library/Preferences/$DUTCH.plist"' EXIT
        defaults write "$DUTCH" AppleLanguages -array en nl
        if "$WORK/$DUTCH" > "$LOG" 2>&1; then
            echo "$2, with Dutch: $(grep Finished "$LOG")"
            exit 0
        fi
    fi
    echo "$2: failed"
    cat "$LOG"
    exit 1
fi

WORK="$(mktemp -d)"
export WORK
trap 'rm -rf "$WORK"' EXIT

# The parser as a library that the test programs link.
for file in md4c entity; do
    cc -c -O2 \
        -Dmd_parse=mdcore_md_parse -Dentity_lookup=mdcore_entity_lookup \
        -Dmd_footnote_label_hash=mdcore_md_footnote_label_hash \
        -Dmd_footnote_label_same=mdcore_md_footnote_label_same \
        "$SRC/pkg/md4c/$file.c" -o "$WORK/$file.o"
done
ar rcs "$WORK/libmdcore_md4c.a" "$WORK/md4c.o" "$WORK/entity.o"

PACKAGES="extensions/syntax pkg/diagram src/base src/document src/layout src/text src/svg src/source src/formula src/extension src/history extensions/mermaid"
echo "${*:-$PACKAGES}" | tr ' ' '\n' | xargs -n 1 -P 4 "$SRC/test.sh" --package

if [ "$(uname)" != Darwin ] || [ $# -gt 0 ]; then
    exit 0
fi

# Paper (print and export) and picture replacement through the C API: the
# library, with a renderer that has no surface, so no window and no GPU.
# The library build needs Xcode's Metal compiler, as the app build does.
MDCORE_OPTIMIZATION="${MDCORE_OPTIMIZATION:-none}" "$SRC/build.sh" "$WORK/lib"
xcrun clang -fobjc-arc -O1 -I"$SRC/include" "$SRC/tests/paper.m" "$WORK/lib/libmdcore.a" \
    -framework Foundation -framework CoreText -framework CoreGraphics -framework QuartzCore \
    -framework Metal -framework PDFKit -o "$WORK/paper-tests"
"$WORK/paper-tests" "$SRC/../samples"
