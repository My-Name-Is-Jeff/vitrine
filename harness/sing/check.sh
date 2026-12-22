#!/bin/sh
# Every check of the harness that needs no model, side by side: they mostly wait on the clock, about a minute in all.
#   ./build.sh && ./check.sh
set -e
cd "$(dirname "$0")"
logs=$(mktemp -d "${TMPDIR:-/tmp}/sing.XXXXXX")
trap 'rm -rf "$logs"' EXIT
for name in hold cap rate starved boundary placing front instruments start break behind loading faults; do
    (build/sing "$name" > "$logs/$name" 2>&1 || touch "$logs/failed") &
done
wait
grep -hv '^  log ' "$logs"/[a-z]*
[ ! -e "$logs/failed" ]
