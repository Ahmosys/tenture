# Tenture

Animated wallpaper changes for macOS: a Swift command-line tool with an optional background process, the resident.

Read `docs/how-it-works.md` before changing the code: architecture, code map, rules to keep, and which files to edit for a new command, setting or transition.

## Commands

- `swift test`: unit tests. Safe at any time. For a single suite: `swift test --filter HistoryTests`.
- `swift build -c release`: builds `.build/release/tenture`. The user runs the version installed by Homebrew, `/opt/homebrew/bin/tenture`, which a build does not touch. To let them try a build, ask first, then run `tenture stop` and `.build/release/tenture start`. During the trial, use `.build/release/tenture` for every command, since the keyboard shortcuts of the user still run the Homebrew version: it does not have the change, and both must come from the same build. Go back with `.build/release/tenture stop` and `tenture start`.
- `sh Tests/ResidentTests.sh`: end-to-end test of the resident. Animates the real desktop, and needs `tenture stop` first and `tenture start` after.
- `sh Tests/NativeTests.sh`: same for native mode. Changes the real macOS wallpaper, then puts it back: ask first.
- `swift -O Tests/Benchmark.swift`: animates the desktop for about two minutes. Same steps around it.

## Trying a change without touching the user's setup

1. Copy the repository to a temporary folder, without `.build`.
2. In the copy, change `local.tenture.resident.` in `Sources/tenture/ResidentClient.swift` and `local.tenture.login` in `Sources/TentureCore/LoginItem.swift`. Otherwise it can reach, or replace, the user's resident.
3. Create a temporary home with `.config/tenture/config.json`: `"mode": "resident"`, `"syncNative": false`, and no `launchAtLogin`: launchd starts the resident without `CFFIXED_USER_HOME`, so it would use the real home.
4. Build the copy, and run it with `CFFIXED_USER_HOME` set to the temporary home. The end-to-end tests create their own: in the copy, they run without stopping the user's resident.
5. Do not change the wallpaper after `tenture stop`, which saves native mode. Stop its resident and delete the copy when you are done.

Its windows still cover the desktop while it runs. Native mode changes the real macOS wallpaper, even from a copy: save it first and restore it.

## Conventions

- Tenture must build with the Xcode Command Line Tools alone. Do not use SwiftUI's `@State`: its macro ships only with Xcode, so the build fails. Keep view state in an `@Observable` class, like `PickerModel`.
- No third-party dependencies.
- Logic goes in `TentureCore`, with unit tests. Anything that needs AppKit goes in `tenture`.
- Measure speed and memory before and after a change to the resident or to image decoding.
- Update the documentation in the same commit. Commands and settings go in `README.md`, behavior in `docs/guide.md`, internals in `docs/how-it-works.md`. A new setting also goes in `config.example.jsonc` and `config.schema.json`.
- The type of a commit decides the next version: see `CONTRIBUTING.md`. release-please writes the version number and `CHANGELOG.md`: do not edit them.
- English everywhere. Conventional Commits, one logical change each.
- When a change you were asked for is finished and `verify` (`.agents/skills/verify`) passes: commit it on a branch, push, open the pull request and fix its CI until it is green, without asking. The user merges: never push to `main`.
- When you hand over a pull request that changes code, offer to run `/code-review medium` on it, and say whether you think it is worth it. Run it only if the user says yes: then fix the real bugs it finds, push them to the same pull request and say there what it found. Do not offer it for documentation only.
- When the user says it is merged: update `main`, delete the branch, then start the next step of the agreed plan.
- Ask only for a product choice, a deletion, a new dependency, or anything that touches the user's running Tenture or real wallpaper. The release pull request of release-please is also merged by the user.
