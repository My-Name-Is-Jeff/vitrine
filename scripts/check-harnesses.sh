#!/usr/bin/env bash
# Builds every harness under harness/ and runs the ones that run on the Mac, so a source file that gains a dependency
# is not found weeks later by a harness that no longer links. Needs a Mac, Xcode and THEOS. It fails when one fails.
#   scripts/check-harnesses.sh                 all of them
#   scripts/check-harnesses.sh prefs lyrics    those folders of harness/
#   scripts/check-harnesses.sh --build-only    only a compile or link that fails counts; a harness that builds and then
#                                              fails is a warning (CI, whose Mac has no GPU and other timing)
# The log of each goes to build/<script>.log beside it.
set -u
cd "$(dirname "$0")/.." || exit 1
export THEOS=${THEOS:-$HOME/theos} HARNESS_BUILD_ONLY=0
[ -x "$THEOS/bin/logos.pl" ] || { echo "check-harnesses: no Theos at $THEOS; set THEOS" >&2; exit 1; }
if [ "${1:-}" = --build-only ]; then HARNESS_BUILD_ONLY=1; shift; fi

HARNESS_WORK=$(mktemp -d "${TMPDIR:-/tmp}/vitrine-harnesses.XXXXXX") || exit 1
export HARNESS_WORK
trap 'rm -rf "$HARNESS_WORK"' EXIT

# The scripts call these to compile. Ahead of the real ones on PATH, they note a compile or link that fails.
mkdir "$HARNESS_WORK/bin"
for tool in xcrun clang clang++ cc swiftc; do
    real=$(command -v "$tool") || continue
    cat > "$HARNESS_WORK/bin/$tool" <<SHIM
#!/bin/sh
"$real" "\$@"
code=\$?
case "$tool \$*" in
    "xcrun "*clang*|"xcrun "*swiftc*|clang*|cc*|swiftc*) [ \$code = 0 ] || echo "$tool" >> "\$HARNESS_BROKEN" ;;
esac
exit \$code
SHIM
    chmod +x "$HARNESS_WORK/bin/$tool"
done

one() {
    script=$1
    name=$(echo "$script" | tr '/' '-')
    export HARNESS_BROKEN="$HARNESS_WORK/$name.broken"
    log="$HARNESS_WORK/$name.log"
    # A harness stuck on a window or a server that does not answer ends after six minutes.
    (cd "$(dirname "$script")" && PATH="$HARNESS_WORK/bin:$PATH" perl -e 'alarm shift; exec @ARGV' 360 \
        sh "$(basename "$script")") > "$log" 2>&1 < /dev/null
    code=$?
    mkdir -p "$(dirname "$script")/build"
    cp "$log" "$(dirname "$script")/build/$(basename "$script" .sh).log"
    if [ $code = 0 ]; then echo "ok      $script"; return; fi
    if [ -s "$HARNESS_BROKEN" ]; then
        echo "BROKEN  $script does not build. Add the new source file or a stand-in for its functions to the script:"
    elif [ "$HARNESS_BUILD_ONLY" = 1 ]; then
        echo "::warning file=$script::builds, then exits with $code"
        return
    else
        echo "FAILED  $script exits with $code:"
    fi
    grep -E 'error:|Undefined symbols|referenced from|^ +"_|FAIL|Assertion' "$log" | head -12 | sed 's/^/        /'
    [ -s "$HARNESS_BROKEN" ] || tail -n 5 "$log" | sed 's/^/        /'
    echo "$script" >> "$HARNESS_WORK/failed"
}
export -f one

scripts=()
for name in "${@:-*}"; do
    had=${#scripts[@]}
    # shellcheck disable=SC2086
    while IFS= read -r script; do scripts+=("$script"); done < <(find harness/$name -name '*.sh' ! -path '*/build/*' | sort)
    [ ${#scripts[@]} -gt "$had" ] || { echo "check-harnesses: no harness called $name" >&2; exit 1; }
done
printf '%s\n' "${scripts[@]}" | xargs -n 1 -P "${JOBS:-3}" bash -c 'one "$0"'

if [ -s "$HARNESS_WORK/failed" ]; then
    echo "check-harnesses: $(wc -l < "$HARNESS_WORK/failed" | tr -d ' ') of ${#scripts[@]} failed" >&2
    exit 1
fi
echo "check-harnesses: ${#scripts[@]} harness scripts done"
