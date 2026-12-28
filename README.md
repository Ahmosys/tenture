# Tenture

[![CI](https://github.com/Ahmosys/tenture/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Ahmosys/tenture/actions/workflows/ci.yml)

Animated wallpaper changes for macOS, from the command line or a keyboard-driven picker.

![The six transitions, one after the other: grow, outer, wipe, wave, slide and fade](docs/transitions.gif)

Tenture picks an image from a folder and reveals it on your screens with a transition, in the spirit of [awww](https://codeberg.org/LGFae/awww) on Linux. *Tenture* is French for a wall hanging.

- **Transitions**: `grow` (a circle opening from the pointer), `outer` (a circle closing on it), `wipe`, `wave`, `slide` and `fade`
- **Random without repeats**: every image is shown once before any comes back
- **History**: go back to earlier wallpapers, even after a restart
- **Picker**: a searchable grid of thumbnails with a folder filter, driven from the keyboard
- **Slideshow**: automatic changes, in random or alphabetical order, with pause and resume, together or for each screen
- **Several screens**: the same image everywhere, or a different one on each
- **Placement**: fill, fit or stretch, and the part of the image to keep
- **Your own command at each change**: to match the colors of your terminal, for example
- **Light**: native Swift, no third-party dependencies, no CPU use when idle

## Install

Tenture targets macOS 14 or later, on Apple silicon and Intel, and is tested on macOS 27.

1. Install it with [Homebrew](https://brew.sh):

   ```sh
   brew install ahmosys/tap/tenture
   ```

2. Create your settings, then set `directory` to your wallpaper folder:

   ```sh
   mkdir -p ~/.config/tenture
   cp -n "$(brew --prefix)/share/tenture/config.example.jsonc" ~/.config/tenture/config.json
   ln -s "$(brew --prefix)/share/tenture/config.schema.json" ~/.config/tenture/
   ```

3. Start the background process, now and at each login:

   ```sh
   tenture start
   tenture login on
   ```

Tenture has no keyboard shortcuts of its own. Bind `tenture random`, `tenture previous` and `tenture pick` to keys with the launcher or hotkey app of your choice.

**To update**, run `brew upgrade tenture`. The background process moves to the new version at the next wallpaper change, or at once with `tenture start`.

**To uninstall**, stop Tenture and remove its login agent first, then delete it and its files:

```sh
tenture login off
tenture stop
brew uninstall tenture
rm -r ~/.config/tenture ~/Library/Application\ Support/Tenture ~/Library/Caches/Tenture
```

### Build from source

Building requires Swift 6.2 or later, which comes with Xcode 26 and needs macOS 15.6. The Command Line Tools are enough: `xcode-select --install`.

1. Download and build Tenture, in a folder that you will keep:

   ```sh
   git clone https://github.com/Ahmosys/tenture.git
   cd tenture
   swift build -c release
   ```

2. Make the command available everywhere. Save this script as `tenture` in a folder of your `PATH`, and make it executable with `chmod +x`:

   ```sh
   #!/bin/sh
   exec "/path/to/tenture/.build/release/tenture" "$@"
   ```

3. Follow the steps 2 and 3 above, with the `config.example.jsonc` and `config.schema.json` of the repository. Give `ln` the full path of the schema.

To update, run `tenture stop`, `git pull`, build again, then run `tenture start`. To uninstall, follow the steps above without `brew`, then delete your script and the folder of the repository.

## Commands

| Change the wallpaper | |
|---|---|
| `tenture random` | Random image. Add `--collection NAME` for a single top-level folder |
| `tenture next` | Following image, in the order of `sorting` |
| `tenture previous` | Earlier wallpaper |
| `tenture pick` | Choose in the [picker](docs/guide.md#picker) |
| `tenture set PATH` | A given file |

| Options of these commands | |
|---|---|
| `--transition NAME` | `grow`, `outer`, `wipe`, `wave`, `slide`, `fade` or `random` |
| `--angle DEGREES` | Direction of `wipe` and `wave`, from 0 to 360 |
| `--duration SECONDS` | From 0.1 to 5 |
| `--scaling NAME`, `--anchor NAME` | [Placement](docs/guide.md#placement) of this image |
| `--display NAME` | Change [one screen](docs/guide.md#several-screens) only: `cursor`, or a name such as `dell` |
| `--dry-run` | Choose and decode the image without showing it |

| Control Tenture | |
|---|---|
| `tenture start`, `stop`, `status` | Start or stop the background process, or show whether it runs |
| `tenture mode [resident\|native]` | Show or change the [mode](docs/guide.md#modes) |
| `tenture login [on\|off]` | Show or change the [start at login](docs/guide.md#start-at-login) |
| `tenture auto [INTERVAL\|off]` | Show or change the interval of the [slideshow](docs/guide.md#slideshow), such as `30m` |
| `tenture auto pause\|resume\|toggle` | Pause the slideshow, or continue. Accepts `--display NAME` |

| Look around | |
|---|---|
| `tenture current` | Wallpaper of each screen |
| `tenture history` | Earlier wallpapers, latest first |
| `tenture check` | Mistakes in the settings, such as a wrong value, an unknown key or a missing folder |
| `tenture list` | Images of the library. Accepts `--collection NAME` |
| `tenture preview` | Loop over the transitions in a window, until Esc |
| `tenture demo` | Play the transitions over the desktop, without changing the wallpaper |
| `tenture help`, `version` | List the commands, or show the version |

## Settings

Settings are in `~/.config/tenture/config.json`, where comments are allowed. [config.example.jsonc](config.example.jsonc) explains each one.

| Key | Default | Role |
|---|---|---|
| `directory` | `"~/Pictures/walls"` | Folder of the wallpapers, with its subfolders |
| `exclude` | `[]` | Top-level folders to ignore |
| `transition` | `"random"` | Transition of a change |
| `duration` | `1.1` | Length of the transition, in seconds |
| `angle` | `0` | Direction of `wipe` and `wave` in degrees, clockwise: `0` goes right, `90` down |
| `mode` | not set | `"resident"` or `"native"` |
| `syncNative` | `true` | Also update the macOS wallpaper in resident mode |
| `launchAtLogin` | `false` | Start the resident at login |
| `autoChange` | `"off"` | Time between two automatic changes |
| `sorting` | `"random"` | Order of `next` and of the slideshow |
| `scaling` | `"fill"` | How an image is adapted to the screen |
| `anchor` | `"center"` | Part of the image that `fill` keeps |
| `background` | `"#000000"` | Color of the bars with `fit` |
| `pickerStyle` | `"standard"` | [Look of the picker](docs/guide.md#picker): `"standard"` or `"glass"` |
| `escClearsSearch` | `true` | Esc clears the search of the picker before closing it |
| `onChange` | `""` | [Command](docs/guide.md#a-command-at-each-change) to run at each change |
| `displays` | `{}` | `directory`, `autoChange` and `sorting` of [a single screen](docs/guide.md#a-slideshow-for-each-screen) |

With the `$schema` line of the example, editors such as VS Code and Zed explain each key, suggest its values and point out mistakes. It reads [config.schema.json](config.schema.json), linked during the installation.

Every key is optional. An edit applies as soon as the file is saved, without restarting anything: at once for the slideshow, and from the next change for the rest. Only `launchAtLogin` [can wait longer](docs/guide.md#start-at-login). After a [mistake](docs/guide.md#mistakes-in-the-settings), the last valid settings still apply.

## Limits

- The transition and placement settings apply to all screens together.
- `previous` does not restore dynamic wallpapers, separate wallpapers per Space, or the placement options of a single change.

## Documentation

- [Guide](docs/guide.md): how each feature behaves
- [How it works](docs/how-it-works.md): architecture, code map, tests and benchmarks
- [Contributing](CONTRIBUTING.md): how to report a problem or propose a change

## Credits

The desktop window and the wipe transition are adapted from [WalBridge](https://github.com/paul-cch/WalBridge/tree/a6c17dac4716ac4bf98a8663566aeaabbca24c32/tools) by Paul Couach, under the MIT license. See [LICENSE-WalBridge](LICENSE-WalBridge). The slideshow follows the one of [wpaperd](https://github.com/danyspin97/wpaperd). The photos come from [Pexels](https://www.pexels.com).

## License

[MIT](LICENSE)
