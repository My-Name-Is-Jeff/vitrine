#!/bin/sh
# Builds and runs the block list check for the Mac: Shared/ArtistBlock/ArtistBlock.m as the tweak compiles it,
# shim/ standing in for UIKit.
set -e
cd "$(dirname "$0")"
SRC=../../tweak/Sources
mkdir -p build
xcrun clang -fobjc-arc -O0 -g -Wall -Werror -target arm64-apple-macos13.0 -I shim -I "$SRC" \
    check.m "$SRC"/Shared/ArtistBlock/ArtistBlock.m -framework Foundation -o build/check
build/check
