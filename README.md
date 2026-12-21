# Tenture

Animated wallpaper changes for macOS, from the command line.

Tenture picks an image from a folder and reveals it on every screen with a transition, in the spirit of [awww](https://codeberg.org/LGFae/awww) on Linux. *Tenture* is French for a wall hanging.

- Four transitions: `grow` (a circle opening from the pointer), `wipe`, `slide` and `fade`
- Random draws that show every image once before repeating
- A history, to go back to earlier wallpapers
- A picker with thumbnails, driven from the keyboard
- Two modes: a background process for smooth changes, or the native macOS wallpaper
- No third-party dependencies

## Install

Requires macOS 14 or later and a Swift 6.2 toolchain. The Xcode Command Line Tools are enough.

```sh
swift build -c release
```

The executable is `.build/release/tenture`. To call it from anywhere, put a small script named `tenture` in a folder of your `PATH`:

```sh
#!/bin/sh
exec "/path/to/tenture/.build/release/tenture" "$@"
```

## Usage

```sh
tenture random                          # random wallpaper
tenture random --collection nature      # from one top-level folder
tenture previous                        # back to the previous wallpaper
tenture pick                            # choose an image in the picker
tenture set ~/Pictures/walls/lake.jpg   # show a given file
```

These four commands accept:

| Option | Effect |
|---|---|
| `--transition NAME` | `grow`, `wipe`, `slide`, `fade` or `random` |
| `--duration SECONDS` | From 0.1 to 5 |
| `--dry-run` | Choose and decode the image without showing it |

Other commands:

| Command | Effect |
|---|---|
| `tenture current` | Wallpaper of each screen |
| `tenture history` | Earlier wallpapers, latest first |
| `tenture list [--collection NAME]` | Images available to `random` and `pick` |
| `tenture mode [resident\|native]` | Show or change the mode |
| `tenture login [on\|off]` | Show or change whether the resident starts at login |
| `tenture preview` | Loop over the transitions in a window, until Esc |
| `tenture demo` | Play the transitions over the desktop, without changing the wallpaper |

If you call `tenture` several times during a transition, only the last call runs next.

### Picker

`tenture pick` opens a panel with the images of the library, on the screen of the pointer. The current wallpaper is selected, outlined in your macOS accent color.

| Key | Effect |
|---|---|
| Letters | Search in names and folders. Several words must all match |
| Arrows | Move the selection |
| Return, or a click | Apply |
| Esc, or a click elsewhere | Close |

Thumbnails are created the first time they are displayed, then kept in `~/Library/Caches/Tenture`. You can delete this folder at any time.

## Settings

`~/.config/tenture/config.json`. To start from a commented file, copy [config.example.jsonc](config.example.jsonc):

```sh
mkdir -p ~/.config/tenture
cp -n config.example.jsonc ~/.config/tenture/config.json
```

Comments are allowed, and the commands that change a setting keep them. Without this file, the defaults are:

```json
{
  "directory": "~/Pictures/walls",
  "exclude": ["iphone-17", "avatars"],
  "transition": "random",
  "duration": 1.1
}
```

- `directory` is searched with its subfolders for JPEG, PNG, HEIC and WebP files.
- `exclude` lists top-level folders to ignore. `set` can still use them.
- `mode` is added by `tenture mode`.
- `syncNative` is optional. Set it to `false` to leave the macOS wallpaper alone in resident mode.
- `launchAtLogin` is optional. Set it to `true` to start the resident at login.

A file must contain the four keys of the example.

## Modes

| | `resident` | `native` |
|---|---|---|
| Who draws the wallpaper | Tenture, in a window below the Finder icons | macOS |
| Background process | Yes, about 85 MB | None |
| Transitions | Smooth | Can stutter with large images |
| macOS wallpaper setting | Updated 1 second after the last change | Updated during the transition |

The memory figure was measured with a 4K-class and a Retina display. It depends on the size of the images.

In resident mode, the process starts by itself at the first change. After a login, the macOS wallpaper stays visible until then.

To start the resident at login instead, run `tenture login on`. This saves `launchAtLogin` in the settings and adds `~/Library/LaunchAgents/local.tenture.login.plist`. You can also edit the setting by hand: `false` applies from the next login, and `true` once you have changed the wallpaper one time. macOS can list Tenture in System Settings, under Login Items, where you can block it too. If you move the executable, run `tenture login on` again.

macOS always keeps its own wallpaper below the one Tenture draws. The login screen uses it, and so do some screenshot tools when they hide the desktop icons. This is why the resident updates it too. If your Spaces have different wallpapers, each one is updated when you visit it.

`tenture start` and `tenture stop` are shortcuts for the two modes, and `tenture status` shows the active one.

## Limits

- A change applies to all connected screens. You cannot pick a different image for each one.
- Dynamic wallpapers, crop settings and separate wallpapers per Space are not restored by `previous`.
- The history keeps the last 100 changes. The resident has its own, which starts again from the native one each time the process starts.

## Development

| Path | Content |
|---|---|
| `Sources/TentureCore` | Commands, settings, history, locks, image decoding, picker logic, message format. No UI |
| `Sources/tenture` | AppKit side: windows and transitions, the picker, the two modes, the command-line entry point |
| `Tests` | Unit tests of `TentureCore`, and a script for the resident mode |

```sh
swift test                      # unit tests
tenture mode native
sh Tests/ResidentTests.sh       # animates the desktop, needs a release build
```

The script ends in native mode with your settings restored. Run `tenture mode resident` to go back to the resident.

How the resident works: the command decodes the image, sends the pixels through a local message port, then exits. The process keeps a single copy in graphics memory, shared by all screens. This keeps the image decoder's caches out of it.

Its logs are in the system log:

```sh
log show --last 1h --info --predicate 'subsystem == "local.tenture"'
```

The histories are in `~/Library/Application Support/Tenture`.

## Credits

The desktop window and the wipe transition are adapted from [WalBridge](https://github.com/paul-cch/WalBridge/tree/a6c17dac4716ac4bf98a8663566aeaabbca24c32/tools) by Paul Couach, under the MIT license. See [LICENSE-WalBridge](LICENSE-WalBridge).

## License

Tenture is available under the [MIT license](LICENSE).
