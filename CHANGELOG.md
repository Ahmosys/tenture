# Changelog

## [0.6.0](https://github.com/Ahmosys/tenture/compare/v0.5.0...v0.6.0) (2026-12-25)


### Features

* add the usual Mac shortcuts to the picker ([5b9652e](https://github.com/Ahmosys/tenture/commit/5b9652ef92b131e18a72a94c6146403ca18cd100))
* clear the search of the picker with Esc ([95426dc](https://github.com/Ahmosys/tenture/commit/95426dc74324f825d718aa7f6a4598e18f92e8a8))
* select with the pointer in the picker ([8172e86](https://github.com/Ahmosys/tenture/commit/8172e86d01f4b694710ca571b0785ed0fadd237f))


### Bug Fixes

* accept the editing shortcuts in the search of the picker ([4a94b98](https://github.com/Ahmosys/tenture/commit/4a94b98c1d55bc7bb5d5f0f25380a3c5e9449c33))

## [0.5.0](https://github.com/Ahmosys/tenture/compare/v0.4.0...v0.5.0) (2026-12-25)


### Features

* add a Liquid Glass style to the picker ([53a1074](https://github.com/Ahmosys/tenture/commit/53a10745bfa64c585a06529d5cff9862f97cd8e4))

## [0.4.0](https://github.com/Ahmosys/tenture/compare/v0.3.0...v0.4.0) (2026-12-25)


### Features

* filter the picker by folder ([5db3932](https://github.com/Ahmosys/tenture/commit/5db39326f54c4e0d8c9dbac13d20a76d115dfaea))

## [0.3.0](https://github.com/Ahmosys/tenture/compare/v0.2.0...v0.3.0) (2026-12-24)


### Features

* run a command after each wallpaper change ([0639411](https://github.com/Ahmosys/tenture/commit/0639411c5a4c314b1c11edfa81f980779074dddd))

## [0.2.0](https://github.com/Ahmosys/tenture/compare/v0.1.0...v0.2.0) (2026-12-24)


### Features

* install with Homebrew ([fb0bfe6](https://github.com/Ahmosys/tenture/commit/fb0bfe61e1c0d5a61c63f8a30a887a9d29dce7ae))
* replace the background process after an update ([baae3fd](https://github.com/Ahmosys/tenture/commit/baae3fd989c68b0a74120471b7e07fa9231452a2))

## 0.1.0 (2026-12-22)

First version of Tenture: animated wallpaper changes for macOS, from the command line or a keyboard-driven picker.

### Features

* Four transitions: `grow`, `wipe`, `slide` and `fade`
* Random draws without repeats, alphabetical order, and a history to go back
* A picker with thumbnails and search, driven from the keyboard
* A slideshow with pause and resume, together or for each screen
* The same image on all screens, or a different one on each
* Placement of the image: `fill`, `fit` or `stretch`, with the part to keep
* A light background process for smooth animations, which can start at login, or a native mode without any
* Settings that apply as soon as they are saved, with a schema for editors and an explanation of mistakes

### Requirements

* macOS 14 or later. Tested on macOS 27
* Swift 6.2 or later to build it: there is no download yet
