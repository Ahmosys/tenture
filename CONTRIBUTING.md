# Contributing

Bug reports, ideas and pull requests are welcome. For a large change, open an issue first, so that we agree on it before you write the code.

## Set up

[Build Tenture from source](README.md#build-from-source), then read [How it works](docs/how-it-works.md): it has the code map, the rules to keep, and the files to edit for a new command, setting or transition.

## Make a change

1. Create a branch.
2. Put the logic in `TentureCore`, with unit tests, and what touches the desktop in `tenture`. Do not add third-party dependencies.
3. Update the documentation in the same commit.
4. Run `swift test`. If you changed the resident, the native mode or an animation, also run the [end-to-end tests](docs/how-it-works.md#tests), which animate your desktop.
5. Open a pull request. The CI must pass.

Use English and [Conventional Commits](https://www.conventionalcommits.org), such as `fix: keep the pause after a restart`, with one logical change per commit.

If you work with a coding agent, [AGENTS.md](AGENTS.md) tells it how to try a change without touching your own setup.

## Versions

Tenture follows [Semantic Versioning](https://semver.org). The version covers what users rely on: the commands and their options, the exit statuses, and the settings. The text that the commands print, the files in `~/Library` and the Swift code can change at any time.

The type of the commits decides the next version:

| Commit | Before 1.0 | From 1.0 |
|---|---|---|
| `feat!:`, `fix!:` or any other type with `!`: something that worked must be changed by the user | 0.**2**.0 | **2**.0.0 |
| `feat:` | 0.**2**.0 | 1.**1**.0 |
| `fix:`, `perf:`, `revert:` | 0.1.**1** | 1.0.**1** |
| Other types | No release | No release |

For example, a renamed setting or a removed option is a breaking change. A new setting whose default keeps the current behavior is not.

### Publish a version

[release-please](https://github.com/googleapis/release-please) keeps a pull request open with the next version and its changelog, written from the commits. Merge it once its CI passes: the release workflow creates the tag, builds the archive for Apple silicon and Intel, publishes the release with it, then updates the formula in [homebrew-tap](https://github.com/Ahmosys/homebrew-tap). Do not edit the version number or `CHANGELOG.md` elsewhere. In `release-please-config.json`, only the types that lead to a release are visible in the changelog: showing another one would make it publish versions too.

If a job of the workflow fails, run that job again, not the others. The release stays a draft until its archive is attached. `sh Scripts/package.sh` builds the same archive locally, in `.build/package`, and `sh Scripts/formula.sh ARCHIVE` prints its formula.

The archive is not signed with an Apple developer account. Anyone can check that it comes from this repository with `gh attestation verify FILE --repo Ahmosys/tenture`.
