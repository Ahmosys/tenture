#!/bin/sh
# End-to-end check of the resident mode on the real desktop.
# Needs a release build and native mode. Restores config.json on exit.
set -eu
tenture=.build/release/tenture
test "$("$tenture" status)" = Native
before=$("$tenture" current)
history=$("$tenture" history)
config="$HOME/.config/tenture/config.json"
saved=$(mktemp)
cp "$config" "$saved"
trap '"$tenture" stop; cp "$saved" "$config"; rm "$saved"' EXIT
"$tenture" mode resident
grep -Eq '^ *"mode" ?: "resident"' "$config"
test "$("$tenture" status)" = 'Resident active'
"$tenture" random --transition wipe | grep 'in resident mode'
test "$("$tenture" current)" != "$before"
"$tenture" previous --transition grow | grep 'in resident mode'
test "$("$tenture" current)" = "$before"
"$tenture" mode native
grep -Eq '^ *"mode" ?: "native"' "$config"
test "$("$tenture" status)" = Native
test "$("$tenture" current)" = "$before"
test "$("$tenture" history)" = "$history"
echo "Resident smoke test passed"
