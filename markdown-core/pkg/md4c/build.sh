#!/bin/sh
# Builds the parser as a library, libmdcore_md4c.a, for a program of Odin
# that has the core in it (the tests, the Linux app).
#
#   markdown-core/pkg/md4c/build.sh <output directory>
#
# The public names are changed, so that a host with its own copy of the
# parser has no symbol conflict.
set -eu

OUT="${1:?usage: build.sh <output directory>}"
HERE="$(cd "$(dirname "$0")" && pwd)"
for file in md4c entity; do
    cc -c -O2 -fPIC -Dmd_parse=mdcore_md_parse -Dentity_lookup=mdcore_entity_lookup \
        -Dmd_footnote_label_hash=mdcore_md_footnote_label_hash \
        -Dmd_footnote_label_same=mdcore_md_footnote_label_same \
        "$HERE/$file.c" -o "$OUT/$file.o"
done
ar rcs "$OUT/libmdcore_md4c.a" "$OUT/md4c.o" "$OUT/entity.o"
