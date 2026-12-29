# Packaging the macOS games to run on another Mac

LLM-generated; not reviewed by a human.

`scripts/native-build.py` makes binaries that start only on the Mac that built them. Four things
tied them to it. `scripts/package-macos-games.py` removes three, and a build setting the fourth.

| Tie | Fix |
|---|---|
| Libraries loaded by absolute path: Homebrew's OpenAL and Vulkan loader, this repository's FFmpeg | copied into `Frameworks/`, every load command repointed |
| The Vulkan loader needs a driver manifest on disk | MoltenVK is linked in the loader's place. It exports all 89 `vk*` functions the games import |
| Shaders read from the build directory (`SPIKE_SHADER_DIR` compiled in) | copied into `Resources/Shaders`; whatever starts the game sets the `SPIKE_SHADER_DIR` environment variable |
| Homebrew's bottles and the default build run only on the builder's macOS version | `MACOSX_DEPLOYMENT_TARGET=14.0`, and OpenAL built from source |

The shader path is the one no library check can see. It was found by running the packaged game with
the repository unreadable, so that run is part of the check below.

## Build

```sh
export MACOSX_DEPLOYMENT_TARGET=14.0
./scripts/ci/fetch-probe-deps.sh        # FFmpeg, in a tree that has not built it for another macOS
python3 scripts/native-build.py --level 1 --level 2 --level 3 --level 4 --with-shims --strict-link \
    --build-dir build/native-app-zerohour
python3 scripts/native-build.py --game generals --level 1 --level 2 --level 3 --level 4 \
    --with-shims --strict-link --build-dir build/native-app-generals
scripts/build-macos-app-openal.sh
python3 scripts/package-macos-games.py --zerohour build/native-app-zerohour \
    --generals build/native-app-generals --out build/macos-games
```

The last command also checks the result: no path that exists only here, no missing library, nothing
that needs a macOS later than 14 or imports the one libc++ function 14 lacks, arm64 code, and a valid ad-hoc signature.
`--check <tree>` repeats that on an existing tree.

The packager also strips debug symbols and replaces the builder's user name with `x`s in the source
paths that error messages hold, and the check rejects a binary that still has the home folder's path.
Debug a crash with the unstripped `native_strict_link` in the build directory.

## INI decimals before macOS 26

Apple's libc++ has `std::from_chars` for `float` only from macOS 26, so `INI.cpp` did not compile
for 14. `Dependencies/Utility/Utility/charconv_compat.h` parses with `strtof_l()` there. Every unit
statistic goes through it, so it must return the same bits, or replays would go out of sync.
`scripts/macos-from-chars-test.py` compares the two on 44 edge cases and 3,000,000 random decimals:
value, error code and stopping point. 0 differences. Text such as `nan(1)` is the exception: the NaN's
payload bits can differ. Other platforms still use `std::from_chars`.

## Measured on 2026-12-27 (M1 Pro, macOS 26.6.1, screen locked)

| | Zero Hour | Generals |
|---|---|---|
| Objects | 981 / 981 | 946 / 946 |
| Unresolved symbols | 0 | 0 |
| Packaged, with `/opt/homebrew`, `/usr/local` and the repository denied by `sandbox-exec` | still running after 35 s | still running after 35 s |
| Same, before the shaders were packaged | "cannot read SPIR-V module", exits | not reached |

An independent review compared every system function the app imports with Apple's macOS 14.0 and 15.0
SDKs. None is missing on either, apart from optional ones that are checked for at run time. The
package and launcher tests also run on macOS 15 in CI, with stand-ins for the games.

**Not verified:** the games themselves on a Mac running macOS 14 or 15, any other Mac, and the picture on screen, because
the screen was locked.
