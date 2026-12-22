#!/bin/sh
# End-to-end check of the native mode. It changes the real macOS wallpaper, then puts it back.
#
#     sh Tests/NativeTests.sh [EXECUTABLE]
#
# Needs `tenture stop` first. Works in a temporary home folder: your settings and history are not used.
# Refuses to start when the wallpaper of a display could not be restored.
set -eu
tenture=${1:-.build/release/tenture}
picture=$(cd "$(dirname "$0")/.." && pwd)/docs/picker.png
if [ "$("$tenture" status)" != Native ]; then echo 'Run `tenture stop` first' >&2; exit 1; fi

home=$(cd "$(mktemp -d)" && pwd -P)
export CFFIXED_USER_HOME="$home"
before=$("$tenture" current)
# Dynamic wallpapers are HEIC files or have no file at all: setting them again would lose their options.
if echo "$before" | grep -Eivq ': /.*\.(jpe?g|png|webp)$'; then
    echo "Choose a JPEG, PNG or WebP wallpaper on each display first" >&2
    rm -rf "$home"
    exit 1
fi
names=$(echo "$before" | sed 's/: \/.*//')
if [ -n "$(echo "$names" | sort | uniq -d)" ]; then
    echo "Two displays have the same name" >&2
    rm -rf "$home"
    exit 1
fi
finish() {
    code=$?
    trap - EXIT
    echo "$before" | while IFS= read -r line; do
        "$tenture" set "${line#*: }" --display "${line%%: /*}" --duration 0.1 > /dev/null < /dev/null \
            || echo "Not restored: $line" >&2
    done
    [ "$("$tenture" current)" = "$before" ] || { echo "The wallpaper was not restored. It was: $before" >&2; code=1; }
    rm -rf "$home"
    [ "$code" -eq 0 ] && echo "Native test passed" || echo "Native test failed" >&2
    exit "$code"
}
trap finish EXIT
trap 'exit 1' INT TERM

mkdir -p "$home/.config/tenture" "$home/walls"
for name in a b c; do cp "$picture" "$home/walls/$name.png"; done
echo "{ \"directory\": \"$home/walls\", \"mode\": \"native\", \"duration\": 0.3 }" > "$home/.config/tenture/config.json"

"$tenture" set "$home/walls/a.png" --transition fade | grep 'Completed fade'
test -z "$("$tenture" current | grep -v ": $home/walls/a.png\$")"
"$tenture" next --transition slide | grep 'Completed slide'
test -z "$("$tenture" current | grep ": $home/walls/a.png\$")"
"$tenture" previous --transition grow | grep 'Completed grow'
test -z "$("$tenture" current | grep -v ": $home/walls/a.png\$")"
test "$("$tenture" status)" = Native
