# Generals Launcher

LLM-generated; not reviewed by a human.

A Mac app that downloads the game files from the player's own Steam account and starts Generals or
Zero Hour. It holds both games, packaged as in [`macos-app-package.md`](macos-app-package.md), and
none of EA's files. The design is in
[`../superpowers/specs/2026-12-27-macos-launcher-design.md`](../superpowers/specs/2026-12-27-macos-launcher-design.md).
The player's guide is `Core/Tools/MacLauncher/Resources/How to Play.txt`.

The setup guide opens with the app until the player turns it off, and again from **Setup Guide** or the
Help menu. The text file covers what comes before the app opens. The player types their Steam account
name in the launcher, which remembers it; SteamCMD asks for the password in Terminal.

## Build and share

After the steps in `macos-app-package.md`:

```sh
python3 scripts/package-macos-app.py --games build/macos-games --out build/macos-app
```

Share `build/macos-app/Generals Launcher.zip` (13 MiB). It holds the app and the guide. The binaries
are GPLv3, so whoever gets them must be able to get the source; the guide links to this repository.
Push the commit the app was built from before sharing it.

## Where things go

| Path under `~/Library` | Contents |
|---|---|
| `Application Support/Generals Launcher/Zero Hour` | the Steam download |
| `Application Support/Generals Launcher/SteamCMD` | Valve's SteamCMD |
| `Application Support/Generals Launcher/Download.lock` | locked while a download runs, so a second cannot start |
| `Application Support/Generals Launcher/Registry.ini` | the launcher's settings for the games (`CNC_SETTINGS_FILE`) |
| `Application Support/Command and Conquer Generals* Data` | the games' own saves and options, shared with a build run from Terminal |
| `Logs/Generals Launcher` | each game's last log |

In the games' own `Options.ini` the launcher changes only the two detail-level lines, and none when
Detail is "As set in the game". That is the default for someone who has played before.

## SteamCMD, as measured on 2026-12-27

- Valve's download is Intel-only and updates itself to a universal binary on first run. A Mac that
  has never run an Intel program needs Rosetta for that, so the script offers to install it.
- The program and every library in Valve's download must be signed by Valve's Apple team,
  `MXGJJ98X76`, and the program is checked again before each later download. What SteamCMD installs
  when it updates itself is left to Valve's updater: two of those libraries carry no such signature.
- Valve's wrapper, `steamcmd.sh`, is not signed, so it is not run. The launcher's script does its job:
  library paths, open-file limit, and starting again on exit code 42.
- `@sSteamCmdForcePlatformType windows` makes it fetch Windows files on a Mac.
- It exits 0 when done, and 8 with "No subscription" for an account that does not own the game.
- `steamapps/appmanifest_<app>.acf` in the install folder reaches `StateFlags` 4 when complete.

The last three were measured with an anonymous sign-in: a free Windows app for the download, and
Zero Hour for the refusal.

## Tested

- `swift test --package-path Core/Tools/MacLauncher`: 18 tests, including the download script run
  against a stand-in SteamCMD.
- On 2026-12-28 the launcher's script ran the real SteamCMD, signed in anonymously: it updated itself,
  restarted, and was refused Zero Hour with the message a non-owner sees.
- The launcher's own code fetched and verified the real SteamCMD, and started both packaged games.
  Both were still running after 14 s. Zero Hour was given the full 1728x1117 screen.

**Not verified:** a signed-in download of Zero Hour, clicking through the app on screen, the macOS
"Open Anyway" steps, and any Mac other than the one that built it.
