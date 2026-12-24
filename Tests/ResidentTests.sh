#!/bin/sh
# End-to-end check of the resident mode on the real desktop.
#
#     sh Tests/ResidentTests.sh [EXECUTABLE]
#
# Needs `tenture stop` first. Works in a temporary home folder: your settings, history and macOS wallpaper
# are not used.
set -eu
tenture=${1:-.build/release/tenture}
picture=$(cd "$(dirname "$0")/.." && pwd)/docs/picker.png
if [ "$("$tenture" status)" != Native ]; then echo 'Run `tenture stop` first' >&2; exit 1; fi

home=$(cd "$(mktemp -d)" && pwd -P)
export CFFIXED_USER_HOME="$home"
finish() {
    code=$?
    trap - EXIT
    "$tenture" stop > /dev/null || true
    rm -rf "$home"
    [ "$code" -eq 0 ] || echo "Resident test failed" >&2
    exit "$code"
}
trap finish EXIT
trap 'exit 1' INT TERM

config="$home/.config/tenture/config.json"
mkdir -p "$home/.config/tenture" "$home/common" "$home/own"
for name in common/a common/b common/c own/x own/y; do cp "$picture" "$home/$name.png"; done
# Write the settings. The argument is added to them.
settings() {
    echo "{ \"directory\": \"$home/common\", \"mode\": \"resident\", \"syncNative\": false, \"duration\": 0.3${1:-} }" > "$config"
}
# Print the wallpaper of the first display, then those of the others.
first() { "$tenture" current | sed -n '1s/.*: \//\//p'; }
others() { "$tenture" current | sed -n '2,$s/.*: \//\//p'; }

echo "- Start, change and go back"
settings
"$tenture" start | grep -x 'Resident active'
"$tenture" set "$home/common/a.png" | grep 'in resident mode'
before=$("$tenture" current)
"$tenture" random --transition wipe | grep 'Completed wipe'
test "$("$tenture" current)" != "$before"
"$tenture" previous --transition grow | grep 'Completed grow'
test "$("$tenture" current)" = "$before"

echo "- A single display"
name=$("$tenture" current | sed -n '1s/: \/.*//p')
"$tenture" random --display "$name" | grep 'on 1 display(s)'
test "$(first)" != "$home/common/a.png"
test -z "$(others | grep -vxF "$home/common/a.png")"
"$tenture" previous --display "$name" | grep 'on 1 display(s)'
test "$("$tenture" current)" = "$before"

echo "- A display with its own folder, order and interval"
settings ", \"displays\": { \"$name\": { \"directory\": \"$home/own\", \"sorting\": \"ascending\", \"autoChange\": \"10s\" } }"
"$tenture" next | grep Completed
test "$(first)" = "$home/own/x.png"
test -z "$(others | grep -v "^$home/common/")"
"$tenture" auto | grep "$name: every 10s, ascending"
shared=$(others)
sleep 14
test "$(first)" = "$home/own/y.png"
test "$(others)" = "$shared"

echo "- A command at each change, by hand then by the slideshow"
printf '#!/bin/sh\necho "$TENTURE_WALLPAPER" >> "%s/changes"\necho printed\n' "$home" > "$home/on-change.sh"
chmod +x "$home/on-change.sh"
settings ", \"onChange\": \"$home/on-change.sh\""
"$tenture" set "$home/common/b.png" --duration 3 | grep Completed &
sleep 2
# The transition is not over yet.
test "$(cat "$home/changes")" = "$home/common/b.png"
wait
grep -x printed "$home/Library/Application Support/Tenture/on-change.log"
settings ", \"onChange\": \"$home/on-change.sh\", \"autoChange\": \"10s\", \"sorting\": \"ascending\""
"$tenture" auto resume | grep 'every 10s'
sleep 13
test "$(sed -n 2p "$home/changes")" = "$home/common/c.png"

echo "- A mistake in the settings"
settings ', "sorting": "asc"'
"$tenture" next 2>&1 | grep 'The last valid settings apply'
if "$tenture" check 2> /dev/null; then false; fi
settings
"$tenture" check | grep 'The settings are valid'

echo "- Stop"
"$tenture" stop | grep -x Native
grep -q '"mode": "native"' "$config"
echo "Resident test passed"
