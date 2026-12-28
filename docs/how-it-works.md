# How it works

Tenture is one executable with two roles. The **command** does the heavy work, then exits. The **resident** stays in the background, draws the wallpaper and plays the transitions.

## A change, step by step

```mermaid
sequenceDiagram
    participant C as Command
    participant R as Resident
    participant M as macOS
    C->>C: Take the change lock
    C->>R: Ask for the displays and wallpapers
    R-->>C: State
    C->>C: Choose the image, decode it
    C->>C: Start onChange
    C->>R: Send the pixels
    par Animation
        R->>R: Animate the screens to change
    and Preparation
        C->>C: Decode the next image to disk, and the previous one if needed
    end
    R-->>C: Done
    C->>C: Save the history, exit
    R->>M: Update the hidden wallpaper, 1 second later
```

1. **Lock.** Changes run one at a time. While one runs, only the latest waiting request is kept.
2. **Start.** If `mode` is `resident` and the resident is not running, the command starts it. If it runs another version, the command replaces it.
3. **Choice.** The settings, the history and the current wallpapers decide the image.
4. **Pixels.** `random`, `next` and `previous` usually find their image already decoded on disk: the next one was prepared during the last change, and the one that leaves the screen stays there for `previous`. The picker decodes the image that stays selected, before you confirm. Other changes decode it now.
5. **Animation.** The resident copies the pixels to graphics memory once, straight from the disk for a prepared image, shared by the screens that show the image, and animates them together.

With `--display`, only the pixels of that screen are sent, and only that screen is animated.

Screens change by **groups**. Each screen listed in `displays` is alone in its group, and the others form a shared one. A group has its folder, order and interval, and its own prepared image, decoded for its largest screen. Each screen has its own clock, so that it can be paused alone, but a change in the shared group restarts the count of all its screens. When a change is due, the resident runs `tenture advance` with the IDs of the screens, a command for its own use.

The resident follows the settings file and copies each valid version to disk. While the file has a mistake, the resident and the commands read that copy. `tenture stop` deletes it, so that native mode never uses old settings.

In **native mode** there is no resident. The command covers the desktop with its own window, animates it, changes the macOS wallpaper underneath, then removes the window and exits.

## Code map

`TentureCore` holds the logic, has no UI, and is covered by unit tests. `tenture` holds everything that touches the desktop.

| `Sources/TentureCore` | Role |
|---|---|
| `Command` | Parses the arguments |
| `Settings`, `JSONText` | Read the settings, and edit one key without losing the comments |
| `SettingsCheck` | Explains the mistakes in the settings |
| `History` | Earlier wallpapers, dates of the last changes, and random draws without repeats |
| `NextImages` | Images of `random`, `next` and `previous` for each group, and those to prepare |
| `Slideshow` | Order, interval, clocks and pauses of the automatic changes |
| `Displays` | Description of a screen, choice of `--display`, and groups of screens |
| `Layout` | Placement of an image on a screen |
| `Sweep` | Shape and direction of the edge of `wipe` and `wave` |
| `Images`, `PreparedImage`, `Thumbnails` | Decode images, and keep the next one, the previous one and the thumbnails on disk |
| `JPEG` | Decode large JPEG files with VideoToolbox. ImageIO decodes the other images |
| `EarlyDecoder` | Decodes the image selected in the picker before the user confirms |
| `Frames` | Format of the pixels sent to the resident |
| `ChangeQueue` | Lock between processes |
| `ChangeCommand` | Runs `onChange`, and starts programs that outlive the command |
| `Gallery`, `FolderMenu`, `ActionMenu` | Search, folders, actions and selection of the picker |
| `PickerSize` | Size of the picker on a screen, and where to scroll to show a row |
| `LoginItem` | launchd agent |
| `TentureError` | Every error, with its message |

| `Sources/tenture` | Role |
|---|---|
| `main` | Entry point: runs each command |
| `ResidentClient`, `ResidentServer` | The two sides of the conversation |
| `Stage` | Desktop window and transitions |
| `AutoChange` | Slideshow timer. Runs `tenture advance` |
| `LiveSettings`, `Banner` | Follow the settings file, and show its mistakes |
| `NativeChange` | Native mode |
| `Picker` | Picker panel |
| `Showcase` | `demo` and `preview` |

## Files on disk

| Path | Content |
|---|---|
| `~/.config/tenture/config.json` | Settings |
| `~/Library/Application Support/Tenture` | Histories, locks, a copy of the last valid settings, and the output of `onChange` |
| `~/Library/Caches/Tenture` | Thumbnails, and up to three images per group: the next one, the one shown and the previous one (usually 20 to 80 MB each). Safe to delete |
| `~/Library/LaunchAgents/local.tenture.login.plist` | Agent of `tenture login on` |

## Rules to keep

- **Never decode an image in the resident.** The caches of the image decoder would stay in its memory. This is also why the slideshow runs a separate command.
- **The command and the resident come from the same build.** Only the version number is compared, so stop the resident before you build. After an update, commands can still talk to the previous resident until a change replaces it: keep the `state`, `stop` and `slideshow` messages compatible. Only `render` can change freely.
- **Load the launchd agent again at each start.** macOS refuses to run an agent whose executable was rebuilt since it was loaded.
- **Keep the path the command was run with.** With Homebrew it is a link that survives updates, while the folder it leads to is deleted. The login agent and the slideshow use this path, so do not resolve its links.
- **Do not follow the keyboard with SwiftUI's `scrollTo` in the grid of the picker.** It can lose a call made while the previous one is animating, which leaves the selected image hidden. `PickerModel` scrolls the AppKit view instead.
- **Do not use `@State`.** This SwiftUI macro needs Xcode, and the Command Line Tools must be enough.

## Making a change

| To add | Edit |
|---|---|
| A command | `Command`, then `run` in `main`. Document it in the README |
| A setting | `Settings`, its `init(from:)` included, `config.example.jsonc`, and `config.schema.json`. Document it in the README |
| A transition | `Effect`, `Transition` and the help text in `Command`, then `Stage`, `config.example.jsonc` and `config.schema.json`. Document it in the README |
| A message to the resident | `ResidentMessage` in `ResidentClient`, then `reply` in `ResidentServer` |

Each fact has one home: commands and settings in the README, behavior in the [guide](guide.md), internals here.

## Tests

```sh
swift test                      # unit tests, never touch the desktop
```

GitHub Actions runs them at each push to `main` and on pull requests, with the oldest and the latest supported Xcode, on Apple silicon and Intel. It also builds the archive of a release, runs the resident test below with it, and installs it with Homebrew.

The end-to-end tests animate the real desktop. They need a release build and a stopped resident, and use a temporary home folder instead of your settings and history:

```sh
tenture stop
swift build -c release
sh Tests/ResidentTests.sh       # about 40 seconds, does not touch the macOS wallpaper
sh Tests/NativeTests.sh         # changes the macOS wallpaper, then puts it back
tenture start
```

The native test restores the image of each display, in the active Space and with the default placement. It refuses to start with a dynamic wallpaper, which it could not restore.

## Benchmarks

```sh
tenture stop
swift build -c release
swift -O Tests/Benchmark.swift
tenture start
```

This animates the desktop for about two minutes, with generated images and its own settings. Do not change the wallpaper while it runs. To compare with another version, build it in a separate `git worktree` and pass the path of its executable to the script.

Medians on an M3 Pro with macOS 27.3 and two displays (4448x2502 and 3024x1964), on 27 December 2026, at `888c82f`:

| Measure | Result |
|---|---|
| `random`, next image prepared | 49 ms |
| `random`, nothing prepared | 149 ms |
| `previous` | 43 ms |
| `set`, 4K JPEG | 151 ms |
| `set`, 4K PNG | 136 ms |
| `set`, 24 MP JPEG | 208 ms |
| `current` | 6 ms |
| Resident memory after a change | 74 MB |
| Resident CPU when idle | 0.00 % |

The times cover the whole command, without the animation. They move by up to about 20 % between two runs, so repeat them before you draw a conclusion. The memory varies more: it was 42 or 74 MB in different runs of the same build.
