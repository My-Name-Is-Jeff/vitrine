#!/usr/bin/env bash
# Builds the check for the Mac and runs it against mock.py on 127.0.0.1.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
xcrun clang -fobjc-arc -O2 -Wall -Werror -I ../../tweak/Sources -framework Foundation \
    main.m ../../tweak/Sources/Shared/SponsorBlock/SGSponsorBlockContribute.m -o build/sponsorblock
rm -f build/port
python3 mock.py 0 > build/port 2> build/mock.log &
mock=$!
trap 'kill $mock' EXIT
for _ in $(seq 50); do [ -s build/port ] && break; sleep 0.1; done
./build/sponsorblock "http://127.0.0.1:$(cat build/port)"
