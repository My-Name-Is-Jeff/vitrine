#!/bin/sh
# build.sh: builds check.m against this checkout's PlayerChorus.m as a Mac Catalyst binary and runs it, so no simulator
# is needed.
set -e
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../../tweak/Sources" && pwd)
SDK=$(xcrun --sdk macosx --show-sdk-path)
mkdir -p "$HERE/build"
xcrun -sdk macosx clang -target arm64-apple-ios17.0-macabi -isysroot "$SDK" -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -fobjc-arc -g -Wall -I"$SRC" -DSG_VERSION=\"0.0.0\" \
    "$HERE/check.m" "$SRC/Redesigned/Player/PlayerChorus.m" "$SRC/Shared/Lyrics/LyricsChorus.m" "$SRC/Shared/Lyrics/KaraokeTiming.m" "$SRC/Shared/Lyrics/KaraokeBody.m" "$SRC/Shared/AdBlock/Protobuf.m" \
    -framework UIKit -framework QuartzCore -framework CoreGraphics -framework Foundation -o "$HERE/build/check"
"$HERE/build/check"
