#!/bin/sh
# Build the archive of a release, for Apple silicon and Intel.
#
#     sh Scripts/package.sh [OUTPUT_FOLDER]
#
# Uses its own build folders, so an installed `.build/release/tenture` is left alone.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
output=${1:-$root/.build/package}
mkdir -p "$output"
output=$(cd "$output" && pwd)
cd "$root"

for arch in arm64 x86_64; do
    swift build -c release --product tenture --triple "$arch-apple-macosx14.0" --scratch-path "$output/$arch"
done

folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
lipo -create "$output/arm64/release/tenture" "$output/x86_64/release/tenture" -output "$folder/tenture"
strip -x "$folder/tenture"
codesign --force --sign - --identifier local.tenture "$folder/tenture"
codesign --verify --strict "$folder/tenture"

version=$("$folder/tenture" --version | sed 's/^tenture //')
archive="tenture-$version-macos-universal.tar.gz"
cp LICENSE LICENSE-WalBridge README.md config.example.jsonc config.schema.json "$folder"
tar -czf "$output/$archive" -C "$folder" tenture LICENSE LICENSE-WalBridge README.md config.example.jsonc config.schema.json
cd "$output"
shasum -a 256 "$archive" > "$archive.sha256"
echo "$output/$archive"
