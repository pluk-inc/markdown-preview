#!/bin/sh
# Runs the unit tests of the Markdown core, some packages side by side.
# They need no window and no GPU, but on a Mac the build of the library for
# the tests of paper needs Xcode's Metal compiler, as the app build does.
#
#   markdown-core/test.sh                       all of them
#   markdown-core/test.sh src/text src/source   some packages
set -eu

SRC="$(cd "$(dirname "$0")" && pwd)"
PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

if [ "${1:-}" = --package ]; then
    LOG="$WORK/$(echo "$2" | tr / -).log"
    ALL=
    if [ "$2" = pkg/diagram ]; then
        ALL=-all-packages
    fi
    # With debug information: the layout then checks its records after
    # each layout call (layout/check.odin).
    if odin test "$SRC/$2" $ALL -out:"$WORK/$(echo "$2" | tr / -)-tests" -debug \
        -extra-linker-flags:"-L$WORK -L$SRC/pkg/ratex/lib" > "$LOG" 2>&1; then
        echo "$2: $(grep Finished "$LOG")"
        exit 0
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

PACKAGES="extensions/syntax pkg/diagram src/document src/text src/source src/extension src/history src/svg"
if [ "$(uname)" = Darwin ]; then
    PACKAGES="$PACKAGES src/layout src/formula extensions/mermaid"
fi
echo "${*:-$PACKAGES}" | tr ' ' '\n' | xargs -n 1 -P 4 "$SRC/test.sh" --package

if [ "$(uname)" != Darwin ] || [ $# -gt 0 ]; then
    exit 0
fi

# Paper (print and export) through the C API: the library, with a
# renderer that has no surface, so no window and no GPU. The library
# build needs Xcode's Metal compiler, as the app build does.
"$SRC/build.sh" "$WORK/lib"
xcrun clang -fobjc-arc -O1 -I"$SRC/include" "$SRC/tests/paper.m" "$WORK/lib/libmdcore.a" \
    -framework Foundation -framework CoreText -framework CoreGraphics -framework QuartzCore \
    -framework Metal -framework PDFKit -o "$WORK/paper-tests"
"$WORK/paper-tests" "$SRC/../samples"
