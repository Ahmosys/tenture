#!/bin/sh
set -eu
wall=.build/release/wall
test "$("$wall" status)" = Native
before=$("$wall" current)
history=$("$wall" history)
config="$HOME/.config/wall/config.json"
saved=$(mktemp)
cp "$config" "$saved"
trap '"$wall" stop; cp "$saved" "$config"; rm "$saved"' EXIT
"$wall" mode resident
grep -q '"mode" : "resident"' "$config"
test "$("$wall" status)" = 'Resident active'
"$wall" random --transition wipe | grep 'in resident mode'
test "$("$wall" current)" != "$before"
"$wall" previous --transition grow | grep 'in resident mode'
test "$("$wall" current)" = "$before"
"$wall" mode native
grep -q '"mode" : "native"' "$config"
test "$("$wall" status)" = Native
test "$("$wall" current)" = "$before"
test "$("$wall" history)" = "$history"
echo "Resident smoke test passed"
