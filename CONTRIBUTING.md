# Contributing

Bug reports, ideas and pull requests are welcome. For a large change, open an issue first, so that we agree on it before you write the code.

## Set up

Follow the [installation](README.md#install), then read [How it works](docs/how-it-works.md): it has the code map, the rules to keep, and the files to edit for a new command, setting or transition.

## Make a change

1. Create a branch.
2. Put the logic in `TentureCore`, with unit tests, and what touches the desktop in `tenture`. Do not add third-party dependencies.
3. Update the documentation in the same commit.
4. Run `swift test`. If you changed the resident, the native mode or an animation, also run the [end-to-end tests](docs/how-it-works.md#tests), which animate your desktop.
5. Open a pull request. The CI builds Tenture and runs the unit tests with the oldest and the latest supported Xcode.

Use English and [Conventional Commits](https://www.conventionalcommits.org), such as `fix: keep the pause after a restart`, with one logical change per commit.

If you work with a coding agent, [AGENTS.md](AGENTS.md) tells it how to try a change without touching your own setup.
