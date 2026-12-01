#!/bin/sh
# Builds lib/libmdcore_math.a, the math layout of the Markdown core, for
# Apple silicon and Intel. The library is in the repository, so a build
# of the app needs no Rust: run this only after a change of Cargo.toml,
# Cargo.lock, or src/lib.rs, and commit the new library with that change.
#
#   markdown-core/pkg/ratex/build.sh
#
# It needs Rust with the two targets:
#   rustup target add aarch64-apple-darwin x86_64-apple-darwin
set -eu

cd "$(dirname "$0")"
# The oldest macOS of the app (MACOSX_DEPLOYMENT_TARGET of the project).
export MACOSX_DEPLOYMENT_TARGET=15.0
# No path of the computer of the build in the library.
export RUSTFLAGS="--remap-path-prefix=$HOME=~ --remap-path-prefix=$(pwd)=."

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
