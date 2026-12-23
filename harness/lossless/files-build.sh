#!/bin/sh
# Builds files.m for the Mac (Mac Catalyst, for the UIKit that the tweak's headers bring) and runs it with a home folder
# of its own, so it never touches the user's Documents or defaults.
set -eu
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SRC="$HERE/../../tweak/Sources"
OUT="$HERE/build/files"
rm -rf "$OUT"
mkdir -p "$OUT/gen" "$OUT/home"
SDK=$(xcrun --sdk macosx --show-sdk-path)
"${THEOS:?Set THEOS}/bin/logos.pl" -c generator=internal "$SRC/Shared/Lossless/LosslessQuality.x" > "$OUT/gen/LosslessQuality.m"
xcrun --sdk macosx clang -target arm64-apple-ios17.0-macabi -fobjc-arc -O1 -g -Wall -isysroot "$SDK" \
  -iframework "$SDK/System/iOSSupport/System/Library/Frameworks" -I"$SRC" -I"$SRC/Shared/Lossless" -Wno-deprecated-declarations \
  "$HERE/files.m" "$OUT/gen/LosslessQuality.m" \
  -framework Foundation -o "$OUT/files"
CFFIXED_USER_HOME="$OUT/home" "$OUT/files" "$OUT"
