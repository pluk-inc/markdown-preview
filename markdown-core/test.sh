#!/bin/sh
# Runs the unit tests of the Markdown core. They need no window and no GPU.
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

for package in src/extension src/document src/text src/layout src/history src/svg extensions/mermaid; do
    # With debug information: the layout then checks its records after
    # each layout call (layout/check.odin).
    odin test "$SRC/$package" -out:"$WORK/$(echo "$package" | tr / -)-tests" -debug \
        -extra-linker-flags:"-L$WORK"
done

# The diagram library: its packages, and the oracle test (the SVG of each
# input of its corpus, compared with the one of the upstream renderer).
for package in pkg/diagram/layout pkg/diagram/shared pkg/diagram/diagrams/flowchart pkg/diagram; do
    odin test "$SRC/$package" -out:"$WORK/$(echo "$package" | tr / -)-tests"
done
