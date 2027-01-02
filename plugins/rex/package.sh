#!/bin/bash
set -euo pipefail

tag="${1:?usage: package.sh TAG OUTPUT_DIRECTORY}"
out="${2:?usage: package.sh TAG OUTPUT_DIRECTORY}"
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
name="markdown-rex-$tag-macos"
folder="$work/$name"

ARCHS="arm64 x86_64" "$here/build.sh" "$work/build"
mkdir -p "$folder/bin"
cp "$work/build/markdown-rex" "$folder/bin/"
cp -R "$here/lua" "$folder/"
cp "$here/../../LICENSE" "$here/README.md" "$folder/"

program="$folder/bin/markdown-rex"
lipo "$program" -verify_arch arm64
lipo "$program" -verify_arch x86_64
strip -x "$program"
identity="${CODESIGN_IDENTITY:--}"
stamp=--timestamp
[ "$identity" != - ] || stamp=--timestamp=none
codesign --force --options runtime "$stamp" --identifier sh.pluk.markdown-rex --sign "$identity" "$program"
codesign --verify --strict "$program"

access=
if [ -n "${NOTARY_KEY:-}" ]; then
    access=(--key "$NOTARY_KEY" --key-id "$ASC_API_KEY_ID" --issuer "$ASC_API_ISSUER")
elif [ -n "${NOTARY_PROFILE:-}" ]; then
    access=(--keychain-profile "$NOTARY_PROFILE")
fi
if [ -n "$access" ]; then
    ditto -c -k "$program" "$work/program.zip"
    xcrun notarytool submit "$work/program.zip" "${access[@]}" --wait --timeout 20m --output-format json | tee "$work/notary.json"
    [ "$(plutil -extract status raw "$work/notary.json")" = Accepted ]
fi

COPYFILE_DISABLE=1 tar -czf "$out/$name.tar.gz" -C "$work" "$name"
(cd "$out" && shasum -a 256 "$name.tar.gz" > SHA256SUMS)
