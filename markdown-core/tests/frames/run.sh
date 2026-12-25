#!/bin/sh
# Draws the first screen of each sample, and of the page in this folder
# with pictures, on Linux and compares it with the
# reference pictures in this folder. It also makes a PDF of each sample.
#
#   markdown-core/tests/frames/run.sh <output directory> [--update]
#
# --update makes the frames the new reference pictures.
set -eu

OUT="${1:?usage: run.sh <output directory> [--update]}"
HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$HERE/../.."
mkdir -p "$OUT/lib" "$OUT/pictures"
rm -f "$OUT"/pictures/*.png "$OUT"/pictures/*.pdf
"$CORE/build.sh" "$OUT/lib"
cc -O1 -Wall -Wno-unused-parameter -I"$CORE/include" "$HERE/frames.c" "$OUT/lib/libmdcore.a" \
    $(pkg-config --cflags --libs cairo cairo-pdf cairo-ft egl glesv2 harfbuzz fontconfig freetype2 fribidi libthai) \
    -lunibreak -lm -lpthread -ldl -o "$OUT/frames"
export FONTCONFIG_FILE="$HERE/fonts.conf" LIBGL_ALWAYS_SOFTWARE=1
RESULT=0
REFERENCES="$HERE"
if [ "${2:-}" = --update ]; then
    REFERENCES=-
fi
for folder in "$CORE/../samples" "$HERE"; do
    "$OUT/frames" "$folder" "$REFERENCES" "$OUT/pictures" || RESULT=1
done
if [ "${2:-}" = --update ] && [ "$RESULT" = 0 ]; then
    cp "$OUT"/pictures/*.png "$HERE/"
fi
exit "$RESULT"
