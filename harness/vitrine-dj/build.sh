#!/bin/sh
set -e
cd "$(dirname "$0")"
mkdir -p build
S=../../tweak/Sources
xcrun clang -fobjc-arc -O2 -Wall -Werror -Wno-format-extra-args -I $S -framework Foundation main.m \
    $S/Shared/VitrineDJ/SGDJSets.m $S/Shared/VitrineDJ/SGDJMessages.m $S/Shared/AdBlock/Protobuf.m -o build/vitrine-dj
