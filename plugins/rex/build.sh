#!/bin/sh
set -eu
SRC="$(cd "$(dirname "$0")" && pwd)"
CORE="$SRC/../../markdown-core"
OUT="${1:-$SRC/build}"
mkdir -p "$OUT"
"$CORE/build.sh" "$OUT"
rm -f "$OUT/markdown-rex"
FLAGS=
for ARCH in ${ARCHS:-$(uname -m)}; do FLAGS="$FLAGS -arch $ARCH"; done
xcrun clang $FLAGS -fobjc-arc -O2 -Wall -Wextra -Wno-unused-parameter -mmacosx-version-min=15.0 -I"$CORE/include" \
    "$SRC"/*.m "$OUT/libmdcore.a" -framework AppKit -framework CoreText -framework CoreGraphics \
    -framework QuartzCore -framework Metal -framework ImageIO -framework Quartz \
    -framework UniformTypeIdentifiers -framework Accelerate -o "$OUT/markdown-rex"
