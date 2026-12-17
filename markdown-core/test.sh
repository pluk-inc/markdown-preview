#!/bin/sh
# Runs the unit tests of the Markdown core. They need no window and no GPU,
# but the build of the library for the tests of paper needs Xcode's Metal
# compiler, as the app build does.
#
#   markdown-core/test.sh
set -eu

SRC="$(cd "$(dirname "$0")" && pwd)"
PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

# The parser as a library that the test programs link.
for file in md4c entity; do
    xcrun -sdk macosx clang -c -O2 \
        -Dmd_parse=mdcore_md_parse -Dentity_lookup=mdcore_entity_lookup \
        -Dmd_footnote_label_hash=mdcore_md_footnote_label_hash \
        -Dmd_footnote_label_same=mdcore_md_footnote_label_same \
        "$SRC/pkg/md4c/$file.c" -o "$WORK/$file.o"
done
libtool -static -o "$WORK/libmdcore_md4c.a" "$WORK/md4c.o" "$WORK/entity.o"

for package in src/extension src/document src/text src/layout src/source src/history src/svg src/formula extensions/mermaid extensions/syntax; do
    # With debug information: the layout then checks its records after
    # each layout call (layout/check.odin).
    odin test "$SRC/$package" -out:"$WORK/$(echo "$package" | tr / -)-tests" -debug \
        -extra-linker-flags:"-L$WORK -L$SRC/pkg/ratex/lib"
done

# The diagram library, all of its packages.
odin test "$SRC/pkg/diagram" -all-packages -out:"$WORK/diagram-tests" -debug

# Paper (print and export) through the C API: the library, with a
# renderer that has no surface, so no window and no GPU. The library
# build needs Xcode's Metal compiler, as the app build does.
"$SRC/build.sh" "$WORK/lib"
xcrun clang -fobjc-arc -O1 -I"$SRC/include" "$SRC/tests/paper.m" "$WORK/lib/libmdcore.a" \
    -framework Foundation -framework CoreText -framework CoreGraphics -framework QuartzCore \
    -framework Metal -framework PDFKit -o "$WORK/paper-tests"
"$WORK/paper-tests" "$SRC/../samples"
