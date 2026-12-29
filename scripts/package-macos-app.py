#!/usr/bin/env python3
"""Assemble Generals Launcher.app from the packaged games, and zip it for sharing.

Takes the tree scripts/package-macos-games.py makes, builds the launcher in Core/Tools/MacLauncher,
and writes the app and a zip holding it and How to Play.txt. The app is signed ad hoc: macOS asks
the player to allow it once. See docs/porting/macos-launcher.md.

Usage:
    python3 scripts/package-macos-app.py --games build/macos-games --out build/macos-app
"""

import argparse
import importlib.util
import pathlib
import plistlib
import shutil
import subprocess
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
LAUNCHER = REPO_ROOT / "Core/Tools/MacLauncher"
APP_NAME = "Generals Launcher"
EXECUTABLE = "GeneralsLauncher"
GUIDE = "How to Play.txt"


def load_games_packager():
    path = REPO_ROOT / "scripts/package-macos-games.py"
    spec = importlib.util.spec_from_file_location("package_macos_games", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def run(*command, cwd=REPO_ROOT):
    result = subprocess.run([str(part) for part in command], cwd=cwd, capture_output=True,
                            text=True)
    if result.returncode != 0:
        sys.exit(f"{' '.join(str(part) for part in command)} failed:\n"
                 f"{result.stdout}{result.stderr}")
    return result.stdout.strip()


def info_plist(version, deployment_target):
    return {
        "CFBundleExecutable": EXECUTABLE,
        "CFBundleIconFile": "AppIcon",
        "CFBundleIdentifier": "io.github.willhoff2.generals-launcher",
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": APP_NAME,
        "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": version,
        "CFBundleVersion": version,
        "LSApplicationCategoryType": "public.app-category.strategy-games",
        "LSArchitecturePriority": ["arm64"],
        "LSMinimumSystemVersion": deployment_target,
        "NSHighResolutionCapable": True,
    }


def build_icon(resources, scratch):
    iconset = scratch / "AppIcon.iconset"
    run("swift", LAUNCHER / "Resources/draw-icon.swift", iconset)
    run("iconutil", "--convert", "icns", iconset, "--output", resources / "AppIcon.icns")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--games", type=pathlib.Path, required=True,
                        help="the tree scripts/package-macos-games.py made")
    parser.add_argument("--out", type=pathlib.Path, required=True)
    parser.add_argument("--version", default="1.0")
    args = parser.parse_args()
    if args.out.exists():
        sys.exit(f"{args.out} already exists; remove it or choose another --out")
    games = load_games_packager()
    if games.report(args.games) != 0:
        return 1

    build = ("swift", "build", "-c", "release", "--arch", "arm64", "--package-path", LAUNCHER)
    run(*build)
    binaries = pathlib.Path(run(*build, "--show-bin-path"))

    share = args.out / APP_NAME
    contents = share / f"{APP_NAME}.app/Contents"
    shutil.copytree(args.games, contents)
    (contents / "MacOS").mkdir()
    shutil.copy2(binaries / EXECUTABLE, contents / "MacOS" / EXECUTABLE)
    games.remove_builder_paths(contents / "MacOS" / EXECUTABLE)
    build_icon(contents / "Resources", args.out)
    (contents / "Info.plist").write_bytes(
        plistlib.dumps(info_plist(args.version, games.DEPLOYMENT_TARGET)))
    shutil.copy2(LAUNCHER / "Resources" / GUIDE, share)

    app = contents.parent
    run("codesign", "--force", "--sign", "-", app)
    run("codesign", "--verify", "--deep", "--strict", app)
    archive = args.out / f"{APP_NAME}.zip"
    run("ditto", "-c", "-k", "--keepParent", share, archive)
    print(f"OK: {app}\nOK: {archive} ({archive.stat().st_size / 2**20:.0f} MiB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
