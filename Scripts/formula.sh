#!/bin/sh
# Print the Homebrew formula of a release archive made by `package.sh`.
#
#     sh Scripts/formula.sh ARCHIVE [URL]
#
# The URL is the one of the GitHub release, unless another is given to try the formula before a release.
set -eu
archive=$1
name=$(basename "$archive")
version=${name#tenture-}
version=${version%-macos-universal.tar.gz}
url=${2:-https://github.com/Ahmosys/tenture/releases/download/v$version/$name}
checksum=$(shasum -a 256 "$archive" | cut -d ' ' -f 1)

cat << FORMULA
# Written by the release workflow of https://github.com/Ahmosys/tenture: do not edit it here.
class Tenture < Formula
  desc "Animated wallpaper changes, slideshow and keyboard-driven picker"
  homepage "https://github.com/Ahmosys/tenture"
  url "$url"
  sha256 "$checksum"
  license "MIT"

  depends_on macos: :sonoma

  def install
    bin.install "tenture"
    pkgshare.install "config.example.jsonc", "config.schema.json"
    prefix.install "LICENSE-WalBridge"
  end

  def caveats
    <<~EOS
      To create your settings, then set "directory" to your wallpaper folder:
        mkdir -p ~/.config/tenture
        cp -n #{opt_pkgshare}/config.example.jsonc ~/.config/tenture/config.json
        ln -s #{opt_pkgshare}/config.schema.json ~/.config/tenture/

      After an upgrade, restart the background process if you use it:
        tenture stop && tenture start
    EOS
  end

  test do
    assert_equal "tenture #{version}", shell_output("#{bin}/tenture --version").strip
  end
end
FORMULA
