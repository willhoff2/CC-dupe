# macOS launcher: design

LLM-generated; not reviewed by a human beyond the approval recorded below.

## Intent

Let someone who owns the game on Steam play Generals or Zero Hour on an Apple Silicon Mac without a
terminal, Homebrew or this repository. They get one app, sign in to Steam once, and press Play.

Approved by the maintainer on 2026-12-27. They chose: a self-contained app, no paid signing,
game files from the player's own Steam account with steps, and a choice of the two games.

## Goals

- One app, `Generals Launcher.app`, holding both game binaries and every library they need.
- Runs on arm64 macOS 14 and later.
- Downloads the game files with Valve's SteamCMD, signed in by the player.
- Accepts a folder of game files the player already has.
- Offers fullscreen, skip intro and detail level, and works out the screen size itself.

## Non-goals

Auto-update, Intel Macs, notarization, multiplayer, and any EA content in the app or this repository.

## Anti-goals

- The launcher must never see, store or forward the player's Steam password or Steam Guard code.
- It must never delete or overwrite saves, or game files it did not download.

## Approaches

| Approach | Trade-off |
|---|---|
| **One SwiftUI app with both games inside (chosen)** | one download, one setup, one copy of each library |
| One app per game | duplicates the libraries, the download and the setup; both games use the same Steam files |
| A shell script | smallest, but still a terminal, which is what this replaces |

SteamCMD runs in Terminal rather than behind a sign-in form. A form would look better, but the
launcher would then handle the password.

## How it works

**Game files.** Steam app `2732960` (Zero Hour) contains the base game in `ZH_Generals`, so one
download serves both games. A download is complete when Steam's own `appmanifest_2732960.acf` says
`StateFlags` 4.

**Running a game.** Each binary changes directory to `argv[0]`'s folder, so the launcher starts it
with `argv[0]` inside the game files folder. No symlinks or copies are needed.
Zero Hour finds the base game through `InstallPath`, which the launcher writes to its own settings
file and passes in `CNC_SETTINGS_FILE`.

**Libraries.** The game links MoltenVK directly in place of the Vulkan loader, which removes the
loader and its driver manifest. OpenAL Soft and FFmpeg are built for macOS 14, because Homebrew's
bottles only run on the macOS they were built for.

**Signing.** Ad-hoc only. macOS blocks the first launch; the player allows it in System Settings →
Privacy & Security → Open Anyway. The guide shows the steps.

## Left to the builder

File layout, tests, copy, and the icon (which must not use EA artwork).
