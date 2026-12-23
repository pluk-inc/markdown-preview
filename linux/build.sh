#!/bin/sh
set -eu

OUT="${1:?usage: build.sh <output directory> [flags]}"
shift
HERE="$(cd "$(dirname "$0")" && pwd)"
CORE="$HERE/../markdown-core"
case "$(uname -m)" in
    aarch64) MATH="$CORE/pkg/ratex/lib/linux_arm64" ;;
    x86_64) MATH="$CORE/pkg/ratex/lib/linux_amd64" ;;
    *) echo "error: the Markdown core has no build for $(uname -m)" >&2; exit 1 ;;
esac
mkdir -p "$OUT"
"$CORE/pkg/md4c/build.sh" "$OUT"
if [ "${1:-}" = test ]; then
    shift
    set -- test "$HERE/src" -out:"$OUT/tests" "$@"
else
    VERSION="$(sed -n 's/^MARKETING_VERSION = //p' "$HERE/../Version.xcconfig")"
    glib-compile-schemas --strict --targetdir="$OUT" "$HERE/data"
    set -- build "$HERE/src" -out:"$OUT/markdown-preview" -o:speed -define:VERSION="$VERSION" "$@"
fi
odin "$@" -collection:gtk="$HERE/bindings" -extra-linker-flags:"-L$OUT -L$MATH"
