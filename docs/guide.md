# Guide

How each feature behaves. The commands and settings are listed in the [README](../README.md).

## Modes

| | `resident` | `native` |
|---|---|---|
| Who draws the wallpaper | Tenture, in a window below the Finder icons | macOS |
| Background process | Yes, usually 30 to 90 MB with two displays. More when each shows its own image | None |
| Transitions | Smooth | Can stutter with large images |
| Slideshow and `anchor` | Yes | No |

`tenture start` and `tenture stop` switch between the two and save `mode`. Without this setting, the resident is used only while it is running.

After an update, the next wallpaper change replaces the resident with the new version, and so does `tenture start`. A slideshow that you paused stays paused.

In resident mode, macOS keeps its own wallpaper below the one Tenture draws. The login screen shows it, and so do some screenshot tools. The resident therefore updates it 1 second after the last change, unless `syncNative` is `false`. If your Spaces have different wallpapers, each one is updated when you visit it.

## Changing the wallpaper

- If you call `tenture` several times during a transition, only the last call runs next.
- The history keeps the last 100 changes. Each mode has its own. If you changed the wallpaper in native mode since, the resident starts from the native history.
- `set` can show any file, even outside the library or in an excluded folder.
- `directory` can be a symbolic link, but links inside the library are ignored.

## Several screens

By default, a change applies to all screens. With `--display`, `random`, `next`, `previous`, `pick` and `set` change a single one, and the others stay as they are:

```sh
tenture next --display cursor          # the screen under the pointer, handy for a shortcut
tenture set lake.jpg --display dell    # by name, or a part of it
```

- `tenture current` lists the names. If two screens have the same name, use the ID that the error message shows.
- `tenture previous --display NAME` goes back on that screen only. The history of the others is kept.
- With `pick`, `cursor` is the screen under the pointer when the picker opens.
- `random` and `next` give the same image to all screens, except those with [their own settings](#a-slideshow-for-each-screen).

## Picker

![The picker, a grid of wallpaper thumbnails filtered by a folder and a search](picker.png)

`tenture pick` opens on the screen of the pointer, with the current wallpaper selected. A check mark stays on it when you select another one.

| Input | Effect |
|---|---|
| Letters | Search in names and folders. Several words must all match. The usual shortcuts work, such as ⌘A, ⌘C, ⌘V and ⌘Z |
| ⌘P | Choose a folder to show, with its subfolders. The search then stays in this folder |
| ⌘K | List the actions, with their shortcuts |
| Arrows, or the pointer | Move the selection |
| Arrows with ⌥ or ⇧, or ⌘← and ⌘→ | Move the cursor in the search, or select its text |
| Page Up, Page Down | Move by a screen |
| ⌘↑, ⌘↓ | Go to the first or the last image |
| ⌘R | Select another image at random, among those shown |
| Return, or a click | Apply |
| ⌘Return | Show the image in the Finder |
| ⌘, | Open the settings in your editor for JSON files |
| Esc | Clear the search, or close when it is empty. The cross in the search field clears it too |
| ⌘W, or a click elsewhere | Close |

The **Actions** button at the bottom also opens the list of ⌘K. In it, use the arrows and Return or the pointer to choose, and Esc to go back to the grid. A right click on an image opens it for that image.

In the folder menu, type to search, use the arrows and Return or the pointer to choose, and Esc to clear the search, then to go back to the grid.

The scroll bar shows while the pointer moves over the images. An image that cannot be read has a warning sign.

On a small screen, the picker shows fewer images at once. With VoiceOver, it says the name of each image or folder that you select with the keyboard.

The picker grows slightly as it opens and shrinks as it closes, and its menus grow from their button. With Reduce Motion, in the accessibility settings of macOS, they only fade.

When a search finds nothing in the chosen folder but would in another one, Return or a click on **Search All Folders** shows the whole library.

With `"escClearsSearch": false`, Esc always closes, even with a search.

With `"pickerStyle": "glass"`, the search, the buttons and their menus are made of Liquid Glass, and the images fade below the top and bottom bars. It needs macOS 26: earlier versions keep the standard look.

## Placement

`scaling` adapts an image that does not have the shape of the screen:

| Value | Result |
|---|---|
| `fill` | Covers the screen and cuts what goes past the edges |
| `fit` | Shows the whole image, with bars of the `background` color |
| `stretch` | Covers the screen by changing the proportions of the image |

With `fill`, `anchor` is the part to keep: `center`, `top`, `bottom`, `left`, `right`, `top-left`, `top-right`, `bottom-left` or `bottom-right`. Use `top` when heads are cut, for example.

The settings apply to all images, and the options to a single change: `tenture set portrait.jpg --anchor top`. macOS has no anchor, so native mode and the hidden macOS wallpaper keep the center.

## Slideshow

The slideshow needs the resident. `tenture auto 30m` changes the wallpaper every 30 minutes, and `tenture auto off` stops it. Intervals go from `10s` to `7d` and can be combined, such as `1h30m`. A plain number is in minutes.

- **Order**: `sorting` is `random`, or `ascending` and `descending` by path.
- **Pause**: `tenture auto pause` keeps the current wallpaper until `resume`, which continues with the time that was left. `toggle` suits a keyboard shortcut. A pause ends when the resident stops.
- **Your choice stays**: a wallpaper chosen with `set` or `pick` holds until `next`, `random`, `previous` or `tenture auto resume`. With `--display`, it holds on that screen only.
- **Count**: it starts again at each change, including yours, and continues after a restart.
- **Sleep**: nothing changes while the displays are asleep. A change that was due comes about 10 seconds after they wake up.
- **Edited settings**: a new interval applies as soon as the file is saved.

### A slideshow for each screen

By default, the slideshow gives the same image to all screens. List a screen in `displays` to give it its own:

```jsonc
"displays": {
  "dell":     { "directory": "~/Pictures/walls/nature", "autoChange": "30m" },
  "built-in": { "autoChange": "2h", "sorting": "ascending" }
}
```

- **Names** are those of `--display`, except `cursor`. If several match a screen, an ID wins, then a full name, then the longest part.
- **Missing keys** use the general settings. The screens that are not listed keep changing together.
- **`random` and `next`** use the folder of each screen. `random --collection`, `pick` and `list` use the general `directory`.
- **Pause**: `tenture auto pause --display dell` pauses one screen. Without `--display`, `pause` and `resume` apply to all, and `toggle` pauses them all if one is still running.
- **Interval**: `tenture auto 30m` and `tenture auto off` change the general one only. A screen with its own `autoChange` keeps it.
- **Check**: `tenture auto` shows the slideshow of each screen, and the names that match none.

Two different images use more memory than a shared one, and each listed screen keeps its own decoded images on disk.

## A command at each change

`onChange` is a command that Tenture runs when the transition to a new wallpaper starts, whether you or the slideshow asked for it. The colors of your terminal can then change along with the wallpaper, for example:

```jsonc
"onChange": "~/.config/tenture/on-change.sh"
```

It runs with `/bin/sh`, and finds these variables:

| Variable | Content |
|---|---|
| `TENTURE_WALLPAPER` | Path of the image |
| `TENTURE_DISPLAYS` | Names of the screens that this change gave the image to, one per line |

For example, this script keeps a link to the last wallpaper, for other programs to open. Make yours executable with `chmod +x`:

```sh
#!/bin/sh
ln -sf "$TENTURE_WALLPAPER" ~/.config/tenture/current-wallpaper
```

- **Several images**: when a change gives different images to your screens, the command runs once for each image, one after the other.
- **The same image again**, chosen with `set` for example, also runs it. This is handy to try your script.
- **Read the image from `TENTURE_WALLPAPER`**, not from macOS: in resident mode, macOS gets the new wallpaper about a second after the transition, or never without `syncNative`.
- **Use full paths**, such as `/opt/homebrew/bin/wal`: the slideshow and most hotkey apps do not have the `PATH` of your terminal.
- **Nothing waits for it.** After quick changes, two commands can run at the same time.
- **Do not change the wallpaper from it**: that change would run the command again, without end.
- **If it does not work**, read what it printed after the last change in `~/Library/Application Support/Tenture/on-change.log`.

## Start at login

`tenture login on` saves `launchAtLogin` and adds an agent for launchd, the process manager of macOS. The resident then starts at each login. Nothing starts in native mode.

- If you edit the setting by hand, `false` applies from the next login, and `true` once you have changed the wallpaper with a command. The slideshow does not count.
- macOS can list Tenture in System Settings, under Login Items. Blocking it there wins over the setting.
- If you move the executable, run `tenture login on` again.

## Mistakes in the settings

In resident mode, a mistake never stops the slideshow:

- The last valid settings still apply, to the slideshow and to your commands, even after a restart.
- A banner at the top of the screen names the key to fix. It goes away once the file is valid. *Hide* removes it until the next mistake.
- Commands that write to the file, such as `tenture auto 30m`, refuse to touch it. `tenture stop` still stops the resident, but cannot save the mode.

In native mode nothing runs in the background, so a command that needs the settings fails and explains the mistake.

`tenture check` looks for mistakes at any time. It also reports unknown keys and missing folders, which are not errors: only a file that cannot be used gives the exit status 1.

## Troubleshooting

| Problem | Solution |
|---|---|
| `tenture status` says `Native`, but you want the resident | Run `tenture start` |
| Odd errors after a build from source | The command and the resident come from different builds: `tenture stop`, then `tenture start` |
| The wallpaper no longer changes by itself | Run `tenture auto`: it shows the interval, and any pause |
| Something fails in the background | Read the logs, with the command below |

```sh
log show --last 1h --info --predicate 'subsystem == "local.tenture"'
```
