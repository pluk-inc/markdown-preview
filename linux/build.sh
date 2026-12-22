#!/bin/sh
# Builds the Linux app: the window in linux/src and the Markdown core, as
# one Odin program.
#
#   linux/build.sh <output directory> [more flags for odin]
#
# It needs Odin, `cc`, and the packages that .github/workflows/linux.yml
# installs.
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
odin build "$HERE/src" -out:"$OUT/markdown-preview" -o:speed \
    -collection:gtk="$HERE/bindings" -extra-linker-flags:"-L$OUT -L$MATH" "$@"
