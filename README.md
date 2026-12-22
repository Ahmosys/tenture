# Tenture

Animated wallpaper changes for macOS, from the command line or a keyboard-driven picker.

Tenture picks an image from a folder and reveals it on every screen with a transition, in the spirit of [awww](https://codeberg.org/LGFae/awww) on Linux. *Tenture* is French for a wall hanging.

![The four transitions, one after the other: grow, wipe, slide and fade](docs/transitions.gif)

- Four transitions: `grow` (a circle opening from the pointer), `wipe`, `slide` and `fade`
- Random draws that show every image once before repeating
- A history, to go back to earlier wallpapers
- A picker with thumbnails, driven from the keyboard
- Two modes: a background process for smooth changes, or the native macOS wallpaper
- Optional slideshow, in random or alphabetical order, with pause and resume
- Optional start at login
- No third-party dependencies

## Install

Requires macOS 14 or later and a Swift 6.2 toolchain. The Xcode Command Line Tools are enough.

```sh
swift build -c release
```

To update, run `tenture stop` before this command and `tenture start` after it: the running process and the command must come from the same build.

The executable is `.build/release/tenture`. To call it from anywhere, put a small script named `tenture` in a folder of your `PATH`:

```sh
#!/bin/sh
exec "/path/to/tenture/.build/release/tenture" "$@"
```

Tenture has no keyboard shortcuts of its own. Bind `tenture random`, `tenture previous` and `tenture pick` to keys with the launcher or hotkey app of your choice.

## Usage

```sh
tenture random                          # random wallpaper
tenture random --collection nature      # from one top-level folder
tenture next                            # following wallpaper, in the order you set
tenture previous                        # back to the previous wallpaper
tenture pick                            # choose an image in the picker
tenture set ~/Pictures/walls/lake.jpg   # show a given file
```

These commands accept:

| Option | Effect |
|---|---|
| `--transition NAME` | `grow`, `wipe`, `slide`, `fade` or `random` |
| `--duration SECONDS` | From 0.1 to 5 |
| `--scaling NAME` | `fill`, `fit` or `stretch`. See [Placement](#placement) |
| `--anchor NAME` | Part of the image to keep, such as `top` or `bottom-left` |
| `--dry-run` | Choose and decode the image without showing it |

Other commands:

| Command | Effect |
|---|---|
| `tenture current` | Wallpaper of each screen |
| `tenture history` | Earlier wallpapers, latest first |
| `tenture list [--collection NAME]` | Images available to `random` and `pick` |
| `tenture mode [resident\|native]` | Show or change the mode |
| `tenture login [on\|off]` | Show or change whether the resident starts at login |
| `tenture auto [INTERVAL\|off]` | Show or change the interval of the automatic changes |
| `tenture auto pause\|resume\|toggle` | Pause them, or continue |
| `tenture preview` | Loop over the transitions in a window, until Esc |
| `tenture demo` | Play the transitions over the desktop, without changing the wallpaper |

If you call `tenture` several times during a transition, only the last call runs next.

### Picker

`tenture pick` opens a panel with the images of the library, on the screen of the pointer. The current wallpaper is selected, outlined in your macOS accent color.

![The picker, a grid of wallpaper thumbnails filtered by a search](docs/picker.png)

| Key | Effect |
|---|---|
| Letters | Search in names and folders. Several words must all match |
| Arrows | Move the selection |
| Return, or a click | Apply |
| Esc, or a click elsewhere | Close |

Thumbnails are created the first time they are displayed, then kept in `~/Library/Caches/Tenture`. The next random wallpaper waits there too, already decoded. You can delete this folder at any time.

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

A file must contain these four keys. The others are optional:

- `mode` is `resident` or `native`. Change it with `tenture mode`, which also starts or stops the process. Without it, the resident is used only while it is running.
- `syncNative`, `true` by default, also updates the macOS wallpaper in resident mode.
- `launchAtLogin`, `false` by default, starts the resident at login. See [Start at login](#start-at-login).
- `autoChange`, `"off"` by default, is the time between two automatic changes, and `sorting` their order. See [Automatic changes](#automatic-changes).
- `scaling`, `anchor` and `background` place the image on the screen. See [Placement](#placement).

A change to this file applies to the next wallpaper change, without restarting anything.

### Placement

An image rarely has the exact shape of the screen. `scaling` chooses what to do:

| `scaling` | Result |
|---|---|
| `fill` (default) | Covers the screen and cuts what goes past the edges |
| `fit` | Shows the whole image, with bars of the `background` color, `#000000` by default |
| `stretch` | Covers the screen by changing the proportions of the image |

With `fill`, `anchor` is the part to keep: `center` (default), `top`, `bottom`, `left`, `right`, `top-left`, `top-right`, `bottom-left` or `bottom-right`. Use `top` when heads are cut, for example.

These settings apply to all images. For a single change, use the options: `tenture set portrait.jpg --anchor top`. macOS has no anchor, so native mode and the hidden macOS wallpaper always keep the center.

## Modes

| | `resident` | `native` |
|---|---|---|
| Who draws the wallpaper | Tenture, in a window below the Finder icons | macOS |
| Background process | Yes, usually 30 to 90 MB | None |
| Transitions | Smooth | Can stutter with large images |
| macOS wallpaper setting | Updated 1 second after the last change | Updated during the transition |

The memory was measured with two displays, an external one and a built-in Retina one. It depends on the images, and does not grow with the number of changes.

`tenture start` and `tenture stop` are shortcuts for the two modes, and `tenture status` shows the active one.

### The macOS wallpaper

macOS always keeps its own wallpaper below the one Tenture draws. The login screen uses it, and so do some screenshot tools when they hide the desktop icons. This is why the resident updates it too. If your Spaces have different wallpapers, each one is updated when you visit it.

After a login, you see the macOS wallpaper until the first change. It is the last one you chose, unless `syncNative` is `false`.

### Start at login

In resident mode, the process starts by itself at the first change. To have it ready from the login, run `tenture login on`. This saves `launchAtLogin` in the settings and adds `~/Library/LaunchAgents/local.tenture.login.plist`. Nothing starts in native mode.

Once the agent is installed, launchd also runs the resident when `tenture start` or a change starts it. The process then does not depend on the terminal or app that ran the command. Each start loads the agent again, because macOS refuses to run an agent whose executable was rebuilt since it was loaded.

- If you edit the setting by hand, `false` applies from the next login, and `true` once you have changed the wallpaper one time.
- macOS can list Tenture in System Settings, under Login Items. Blocking it there wins over the setting.
- If you move the executable, run `tenture login on` again.

### Automatic changes

In resident mode, `tenture auto 30m` changes the wallpaper every 30 minutes, and `tenture auto off` stops it. The interval goes from `10s` to `7d`, and can be combined, such as `1h30m`. A plain number is in minutes. This saves `autoChange` in the settings.

`sorting` is the order of these changes and of `tenture next`: `random` (default), or `ascending` and `descending` by path.

- `tenture auto pause` keeps the current wallpaper, and `resume` continues with the time that was left. `toggle` does one or the other, which suits a keyboard shortcut.
- A wallpaper you choose, with `set` or `pick`, stays until you ask for another one with `next`, `random` or `previous`, or until `tenture auto resume`.
- The count starts again at each change, including yours, and continues after a restart. A pause ends when the process stops.
- Nothing changes while the displays are asleep. A change that was due comes about 10 seconds after they wake up.
- If you edit the settings by hand, run `tenture auto` to apply the interval right away.

This works like the slideshow of [wpaperd](https://github.com/danyspin97/wpaperd) on Linux, except that the settings apply to all screens.

## Limits

- A change applies to all connected screens. You cannot pick a different image for each one.
- Dynamic wallpapers, the placement of a single change and separate wallpapers per Space are not restored by `previous`.
- The history keeps the last 100 changes. The resident has its own, kept across restarts. If you changed the wallpaper in native mode since, the resident starts from the native history instead.

## Development

| Path | Content |
|---|---|
| `Sources/TentureCore` | Commands, settings, history, locks, login agent, image decoding and preparation, picker logic, message format. No UI |
| `Sources/tenture` | AppKit side: windows and transitions, the picker, the two modes, the command-line entry point |
| `Tests` | Unit tests of `TentureCore`, a script for the resident mode, and a benchmark |

```sh
swift test                      # unit tests
tenture mode native
sh Tests/ResidentTests.sh       # animates the desktop, needs a release build and a config.json
```

The script ends in native mode with your settings restored. Run `tenture mode resident` to go back to the resident.

How the resident works: the command decodes the image, sends the pixels through a local message port, then exits. The process keeps a single copy in graphics memory, shared by all screens. This keeps the image decoder's caches out of it.

Decoding takes most of the time of a change. While a random wallpaper is animated, the command draws the next one and saves its pixels in `~/Library/Caches/Tenture/next-wallpaper`, usually 20 to 50 MB. The next `tenture random` then only has to read them. Other changes decode their image when you ask for it.

Its logs are in the system log:

```sh
log show --last 1h --info --predicate 'subsystem == "local.tenture"'
```

The histories are in `~/Library/Application Support/Tenture`.

### Benchmarks

```sh
swift build -c release
tenture stop
swift -O Tests/Benchmark.swift
tenture start
```

It animates the desktop for about two minutes. The images are generated from fixed seeds and the settings are its own, so each run does the same work. Your settings, history and images are not used. Do not change the wallpaper while it runs.

Medians on an M3 Pro with macOS 27.3 and two displays (4448x2502 and 3024x1964), on 21 December 2026:

| Measure | Before `b0e3719` | Since `203e506` |
|---|---|---|
| `random`, next image prepared | 147 ms (never prepared) | 58 ms |
| `random`, nothing prepared | 140 ms | 129 ms |
| `set`, 4K JPEG | 128 ms | 131 ms |
| `set`, 4K PNG | 161 ms | 124 ms |
| `set`, 24 MP JPEG | 268 ms | 253 ms |
| `current` | 49 ms | 7 ms |
| Resident memory after a change | 137 MB | 42 MB |
| Resident CPU when idle | 0.00 % | 0.00 % |

The times are those of the whole command, without the length of the animation. Between two runs of the same build, they moved by up to about 20 %, so compare several runs before you conclude anything from a small difference.

To compare with another version, build it in its own folder and give its executable:

```sh
git worktree add ../tenture-old d4b2416
swift build -c release --package-path ../tenture-old
swift -O Tests/Benchmark.swift ../tenture-old/.build/release/tenture
```

## Credits

The desktop window and the wipe transition are adapted from [WalBridge](https://github.com/paul-cch/WalBridge/tree/a6c17dac4716ac4bf98a8663566aeaabbca24c32/tools) by Paul Couach, under the MIT license. See [LICENSE-WalBridge](LICENSE-WalBridge).

The photos in the screenshot and the animation come from [Pexels](https://www.pexels.com).

## License

Tenture is available under the [MIT license](LICENSE).
