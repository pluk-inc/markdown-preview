#!/bin/sh
# Builds the math layout of the Markdown core: lib/libmdcore_math.a for
# Apple silicon and Intel, lib/ios/ and lib/ios_simulator/ for iOS, and
# lib/linux_<arch>/libmdcore_math.a for Linux.
# The libraries are in the repository, so a build of the app needs no
# Rust: run this only after a change of Cargo.toml, Cargo.lock, or
# src/lib.rs, and commit the new libraries with that change.
#
#   markdown-core/pkg/ratex/build.sh          all of them
#   markdown-core/pkg/ratex/build.sh linux    only the ones for Linux
#   markdown-core/pkg/ratex/build.sh ios      only the ones for iOS
#
# It needs a Mac, llvm-strip (it comes with Odin's LLVM), and Rust with
# the six targets:
#   rustup target add aarch64-apple-darwin x86_64-apple-darwin \
#       aarch64-apple-ios aarch64-apple-ios-sim \
#       aarch64-unknown-linux-gnu x86_64-unknown-linux-gnu
set -eu

cd "$(dirname "$0")"
# The oldest systems of the apps (the deployment targets of the projects).
export MACOSX_DEPLOYMENT_TARGET=15.0
export IPHONEOS_DEPLOYMENT_TARGET=26.0
# No path of the computer of the build in the library.
export RUSTFLAGS="--remap-path-prefix=$HOME=~ --remap-path-prefix=$(pwd)=."

build_ios() {
    for name in ios ios_simulator; do
        case "$name" in
            ios) target=aarch64-apple-ios ;;
            ios_simulator) target=aarch64-apple-ios-sim ;;
        esac
        cargo build --release --locked --target "$target"
        mkdir -p "lib/$name"
        strip -S -x -o "lib/$name/libmdcore_math.a" "target/$target/release/libmdcore_math.a"
        ls -l "lib/$name/libmdcore_math.a"
    done
}
if [ "${1:-}" = ios ]; then
    build_ios
    exit 0
fi

STRIP="$(command -v llvm-strip || ls -d /opt/homebrew/opt/llvm*/bin/llvm-strip /usr/local/opt/llvm*/bin/llvm-strip 2>/dev/null | tail -1)"
if [ ! -x "$STRIP" ]; then
    echo "error: llvm-strip is required. Install it with: brew install llvm" >&2
    exit 1
fi
for arch in arm64 amd64; do
    case "$arch" in
        arm64) target=aarch64-unknown-linux-gnu ;;
        amd64) target=x86_64-unknown-linux-gnu ;;
    esac
    cargo build --release --locked --target "$target"
    mkdir -p "lib/linux_$arch"
    "$STRIP" --strip-debug --strip-unneeded -o "lib/linux_$arch/libmdcore_math.a" \
        "target/$target/release/libmdcore_math.a"
    ls -l "lib/linux_$arch/libmdcore_math.a"
done
if [ "${1:-}" = linux ]; then
    exit 0
fi

set --
for target in aarch64-apple-darwin x86_64-apple-darwin; do
    cargo build --release --locked --target "$target"
    set -- "$@" "target/$target/release/libmdcore_math.a"
done
mkdir -p lib
lipo -create "$@" -output lib/libmdcore_math.a
# No debug information and no local names in the library.
strip -S -x lib/libmdcore_math.a
ls -l lib/libmdcore_math.a
build_ios
