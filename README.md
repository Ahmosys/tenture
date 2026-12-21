# Wall

Native macOS wallpaper transitions, in Swift 6. Build with `swift build -c release` and test with `swift test`. The personal wrapper `~/.config/scripts/wallctl` runs the release binary without shadowing /usr/bin/wall.

- `Sources/WallCore`: commands, settings, history, change queue, image decoding and the resident's message format. No UI, covered by the tests.
- `Sources/wall`: AppKit side, isolated to the main actor. `Stage` draws and animates, `NativeChange` and `ResidentServer` are the two modes, `ResidentClient` starts and calls the resident.

```sh
wallctl random
wallctl random --collection natures --transition grow --duration 1.2
wallctl previous
wallctl pick
wallctl current
wallctl history
wallctl list --collection catppuccin
wallctl set "/path/to/image.jpg" --transition wipe --dry-run
wallctl demo
wallctl preview
```

Preview loops until Escape. Demo temporarily overlays all screens for about nine seconds. Neither writes wallpaper settings.

Settings live in ~/.config/wall/config.json. Defaults:

```json
{
  "directory": "~/Pictures/walls",
  "exclude": ["iphone-17", "avatars"],
  "transition": "random",
  "duration": 1.1
}
```

Random scans recursively for JPEG, PNG, HEIC and WebP files. Exclusions and collections refer to top-level folders. Each collection and the entire library have independent shuffle cycles. If every candidate is already displayed, random exits without changing anything. Explicit pick and set bypass exclusions. Effects are grow (pointer or screen center), wipe, slide, fade and random. Duration is 0.1–5 seconds. The old positional set syntax still works.

Changes target all connected screens. Previous consumes the last restorable snapshot, skipping missing files. Up to 100 snapshots and shuffle progress are saved in ~/Library/Application Support/WallCLI/history.json after successful changes. Per-screen restoration uses display IDs, with a shared image fallback after a display change. Dynamic wallpapers, crop settings and individual Spaces are not backed up. A failed display update does not roll back other displays. During a change, only the latest waiting request runs next. Superseded requests exit successfully. Each screen keeps its previous image under the animation while macOS updates. If that image cannot be loaded, the native update waits until the destination covers the screen. The 650 ms minimum after a native update overlaps normal transitions. Only demo fades back to the original desktop.

Desktop window and wipe code adapted from [WalBridge](https://github.com/paul-cch/WalBridge/tree/a6c17dac4716ac4bf98a8663566aeaabbca24c32/tools), copyright Paul Couach, MIT. See LICENSE-WalBridge.

## Modes

```sh
wallctl mode            # show the active mode
wallctl mode resident   # Wall draws the wallpaper itself
wallctl mode native     # macOS draws it, no process stays running
```

The choice is saved as `mode` in config.json. `start` and `stop` are aliases for the two modes. In resident mode, the first change after a login starts the process again, so keyboard shortcuts need no setup. Without a saved `mode`, commands use the resident only while it is running.

The resident keeps the same desktop windows below Finder icons and never sets the native desktop image. The login screen and system contrast decisions may still reflect the native wallpaper, which is also what shows after a login until the first change. Each start initializes resident-history.json from the native history, leaving history.json untouched.

The short-lived CLI decodes images and sends the pixels over a local message port. The resident copies them into one IOSurface per unique image, shared by all displays, so ImageIO caches never accumulate in it. The source color profile is kept. Measured on a 4K and a Retina display: about 85 MB after 4, 8 and 12 changes. The size of the current image changes this figure.

For an interactive smoke test, run `wallctl mode native`, then `sh Tests/ResidentTests.sh` after a release build. This temporarily animates the desktop and restores config.json.

Resident logs: `log show --last 1h --info --predicate 'subsystem == "local.wall"'`.
