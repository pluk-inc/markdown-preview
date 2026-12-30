#!/bin/sh
# Builds libmdcore.a, the Markdown core: the Odin source in src/, the
# extensions in extensions/ with their libraries in pkg/ (the diagram
# library), the parser in pkg/md4c, and the layout of formulas in
# pkg/ratex.
#
#   markdown-core/build.sh <output directory>
#
# The "Build Markdown Core" phase of the app target runs this before the
# link, with Xcode's ARCHS and MACOSX_DEPLOYMENT_TARGET in the environment.
# With PLATFORM_NAME=iphoneos or iphonesimulator, as Xcode sets it, it builds
# for iOS (arm64 only) and reads IPHONEOS_DEPLOYMENT_TARGET.
# It needs the Odin compiler (`brew install odin`) and Xcode's C and Metal
# compilers. On Linux it needs Odin, `cc`, and `ar`, and builds for the
# machine that it runs on.
set -eu

OUT="${1:?usage: build.sh <output directory>}"
SRC="$(cd "$(dirname "$0")" && pwd)"
LIB="$OUT/libmdcore.a"
ARCHS="${ARCHS:-$(uname -m)}"
SDK="${PLATFORM_NAME:-macosx}"
case "$SDK" in
    macosx) MIN_OS="${MACOSX_DEPLOYMENT_TARGET:-15.0}" os=macos suffix= subtarget= math=libmdcore_math.a ;;
    iphoneos)
        MIN_OS="${IPHONEOS_DEPLOYMENT_TARGET:-26.0}" os=ios suffix=
        subtarget=-subtarget:iphone math=ios/libmdcore_math.a ;;
    iphonesimulator)
        MIN_OS="${IPHONEOS_DEPLOYMENT_TARGET:-26.0}" os=ios suffix=-simulator
        subtarget=-subtarget:iphonesimulator math=ios_simulator/libmdcore_math.a ;;
    *) echo "error: the Markdown core has no build for $SDK" >&2; exit 1 ;;
esac
STAMP="$OUT/libmdcore.stamp"
OPTIMIZATION="${MDCORE_OPTIMIZATION:-speed}"
MODULES=
if [ "${MDCORE_SEPARATE_MODULES:-}" = 1 ]; then
    MODULES=-use-separate-modules
fi
# The file list is part of the stamp, so a deleted source file also rebuilds.
# Tests and their data (`*_test.odin`, `testdata/`, the oracle of the
# diagram library) do not change the library, so they are not in the stamp.
STATE="$SDK $ARCHS $MIN_OS $OPTIMIZATION$MODULES $(cd "$SRC" && find src pkg extensions -type f -not -path 'pkg/ratex/target/*' \
    -not -name '*_test.odin' -not -path '*/testdata/*' -not -path 'pkg/diagram/oracle/*' | sort | tr '\n' ' ')"

# The public names of the parser are changed, so that a host app with its
# own copy has no symbol conflict.
MD4C_NAMES="-Dmd_parse=mdcore_md_parse -Dentity_lookup=mdcore_entity_lookup
    -Dmd_footnote_label_hash=mdcore_md_footnote_label_hash
    -Dmd_footnote_label_same=mdcore_md_footnote_label_same"

# Skip the build when nothing changed: same sources, same architectures.
# Only files are compared: a new test file changes the time of its folder,
# and the file list above has each added or deleted source file.
if [ -f "$LIB" ] && [ "$(cat "$STAMP" 2>/dev/null)" = "$STATE" ] &&
   [ -z "$(find "$SRC/src" "$SRC/pkg" "$SRC/extensions" "$SRC/include" "$SRC/build.sh" -type f -newer "$LIB" -not -path '*/pkg/ratex/target/*' \
       -not -name '*_test.odin' -not -path '*/testdata/*' -not -path '*/pkg/diagram/oracle/*' -print -quit)" ]; then
    exit 0
fi

# Xcode runs build phases without Homebrew on the PATH.
PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
if ! command -v odin >/dev/null; then
    echo "error: the Odin compiler is required to build the Markdown core. Install it with: brew install odin (Linux: https://odin-lang.org)" >&2
    exit 1
fi

# The Metal backend embeds the compiled shaders, so they are built into a
# copy of the source folder and the repository stays free of build output.
WORK="$OUT/mdcore-build"
rm -rf "$WORK"
mkdir -p "$WORK"
# A file that is saved while the build runs must count as newer than the
# library, so the library gets the time of this moment.
touch "$WORK/started"
cp -R "$SRC/src" "$WORK/src"
# The extensions and their libraries, beside it, as in the repository: the
# composition file imports "../extensions/<name>", and an extension
# imports "../../src/extension" and "../../pkg/<library>". Copies, not
# links, so each package has one path.
mkdir -p "$WORK/pkg"
cp -R "$SRC/extensions" "$WORK/extensions"
cp -R "$SRC/pkg/diagram" "$WORK/pkg/diagram"
# The fonts of the formulas are bytes of the program: the source reads
# them from pkg/ratex/fonts, two folders up from its package.
mkdir -p "$WORK/pkg/ratex"
cp -R "$SRC/pkg/ratex/fonts" "$WORK/pkg/ratex/fonts"

if [ "$(uname)" = Linux ]; then
    case "$(uname -m)" in
        aarch64) arch=arm64 ;;
        x86_64) arch=amd64 ;;
        *) echo "error: the Markdown core has no build for $(uname -m)" >&2; exit 1 ;;
    esac
    cp -R "$SRC/pkg/cairo" "$SRC/pkg/gles" "$WORK/pkg/"
    odin build "$WORK/src" -build-mode:static -no-entry-point -o:"$OPTIMIZATION" $MODULES -reloc-mode:pic \
        -target:"linux_$arch" -out:"$WORK/odin.a"
    for file in md4c entity; do
        cc -c -O2 -fPIC $MD4C_NAMES "$SRC/pkg/md4c/$file.c" -o "$WORK/$file.o"
    done
    cp "$SRC/pkg/ratex/lib/linux_$arch/libmdcore_math.a" "$WORK/math.a"
    (cd "$WORK" && ar -M <<SCRIPT
CREATE libmdcore.a
ADDLIB odin.a
ADDLIB math.a
ADDMOD md4c.o
ADDMOD entity.o
SAVE
END
SCRIPT
    )
    mv "$WORK/libmdcore.a" "$LIB"
    touch -r "$WORK/started" "$LIB"
    echo "$STATE" > "$STAMP"
    exit 0
fi

xcrun -sdk "$SDK" metal -O2 -target "air64-apple-$os$MIN_OS$suffix" \
    "$SRC/src/renderer/shaders/quad.metal" -o "$WORK/src/renderer/quad.metallib"

set --
for arch in $ARCHS; do
    case "$os $arch" in
        *" arm64") target=darwin_arm64 ;;
        "macos x86_64") target=darwin_amd64 ;;
        *) echo "error: the Markdown core has no build for $os on $arch" >&2; exit 1 ;;
    esac
    odin build "$WORK/src" -build-mode:static -no-entry-point -o:"$OPTIMIZATION" $MODULES \
        -target:"$target" $subtarget -minimum-os-version:"$MIN_OS" -out:"$WORK/odin-$arch.a"
    for file in md4c entity; do
        xcrun -sdk "$SDK" clang -c -O2 -target "$arch-apple-$os$MIN_OS$suffix" \
            $MD4C_NAMES "$SRC/pkg/md4c/$file.c" -o "$WORK/$file-$arch.o"
    done
    # The layout of the formulas: a library that is in the repository
    # (pkg/ratex/README.md), so this build needs no Rust.
    if [ "$os" = macos ]; then
        lipo -thin "$arch" "$SRC/pkg/ratex/lib/$math" -output "$WORK/math-$arch.a"
    else
        cp "$SRC/pkg/ratex/lib/$math" "$WORK/math-$arch.a"
    fi
    libtool -static -no_warning_for_no_symbols -o "$WORK/libmdcore-$arch.a" \
        "$WORK/odin-$arch.a" "$WORK/md4c-$arch.o" "$WORK/entity-$arch.o" "$WORK/math-$arch.a"
    set -- "$@" "$WORK/libmdcore-$arch.a"
done
lipo -create "$@" -output "$LIB"
touch -r "$WORK/started" "$LIB"
echo "$STATE" > "$STAMP"
