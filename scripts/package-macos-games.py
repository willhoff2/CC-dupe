#!/usr/bin/env python3
"""Package the native macOS game binaries with every library they need.

scripts/native-build.py links the games against Homebrew's OpenAL and Vulkan loader and this
repository's FFmpeg, by absolute path, so they only start on the machine that built them. This
copies the binaries and libraries into one tree, repoints every load command inside it, signs it
ad hoc and checks the result:

    <out>/Helpers/{zerohour,generals}
    <out>/Frameworks/*.dylib
    <out>/Resources/Shaders/*.spv
    <out>/Resources/Licenses/*

The game reads its shaders from the build directory unless SPIKE_SHADER_DIR names another, so
whatever starts a packaged game must set that to <out>/Resources/Shaders.

The Vulkan loader is replaced by MoltenVK itself, which exports the same entry points, so no driver
manifest is needed. See docs/porting/macos-app-package.md.

Usage (after building both games with MACOSX_DEPLOYMENT_TARGET=14.0):
    scripts/build-macos-app-openal.sh
    python3 scripts/package-macos-games.py --zerohour <build dir> --generals <build dir> \\
        --out build/macos-games
    python3 scripts/package-macos-games.py --check build/macos-games    # check an existing tree
"""

import argparse
import pathlib
import shutil
import subprocess
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
DEPLOYMENT_TARGET = "14.0"
SYSTEM_PREFIXES = ("/usr/lib/", "/System/Library/")
BUNDLED_PREFIXES = ("@executable_path/../Frameworks/", "@loader_path/")
DEFAULT_OPENAL = REPO_ROOT / "build/macos-app-libs/openal/lib/libopenal.1.dylib"
DEFAULT_MOLTENVK = pathlib.Path("/opt/homebrew/opt/molten-vk/lib/libMoltenVK.dylib")
MOLTENVK_VERSION = "1.4.2"
# Only macOS 26's libc++ has these. A binary that imports one links for 14 with just a warning.
SYMBOLS_NEWER_THAN_TARGET = ("__from_chars_floating_point",)
OPENAL_SOURCE = REPO_ROOT / "build/macos-app-libs/openal-src"
FFMPEG_BUILD = REPO_ROOT / "build/docker/_deps/ffmpeg-build"
LICENSES = {
    "Game-GPLv3.md": REPO_ROOT / "LICENSE.md",
    "OpenAL-Soft-LGPLv2.txt": OPENAL_SOURCE / "COPYING",
    "OpenAL-Soft-BSD-3-Clause.txt": OPENAL_SOURCE / "BSD-3Clause",
    "OpenAL-Soft-PFFFT.txt": OPENAL_SOURCE / "LICENSE-pffft",
    "FFmpeg-LGPLv2.1.txt": FFMPEG_BUILD / "COPYING.LGPLv2.1",
    "MoltenVK-Apache-2.0.txt": pathlib.Path("/opt/homebrew/opt/molten-vk/LICENSE"),
    "GameSpy-BSD-3-Clause.txt": REPO_ROOT / "build/docker/_deps/gamespy-src/LICENSE",
    "MoltenVK-cereal-BSD-3-Clause.txt": REPO_ROOT / "resources/licenses/cereal-BSD-3-Clause.txt",
}
SOURCES = """\
Where to get the source of what this app contains.

Generals and Zero Hour (GPLv3), and the launcher
    https://github.com/willhoff2/CC-dupe
FFmpeg {ffmpeg} (LGPL 2.1 or later), in libavcodec, libavformat, libavutil, libswresample and
libswscale
    https://github.com/FFmpeg/FFmpeg/tree/n{ffmpeg}
    Built by scripts/ci/fetch-probe-deps.sh in the game's repository.
OpenAL Soft, commit {openal} (LGPL 2 or later), in libopenal
    https://github.com/kcat/openal-soft/tree/{openal}
    Built by scripts/build-macos-app-openal.sh in the game's repository.
MoltenVK {moltenvk} (Apache 2.0), in libMoltenVK
    https://github.com/KhronosGroup/MoltenVK/tree/v{moltenvk}
    As built by Homebrew.

The libraries are separate files in Contents/Frameworks, so you can replace them with your own
builds. Sign the app again afterwards: codesign --force --sign - "Generals Launcher.app"
"""


def run(*command):
    result = subprocess.run([str(part) for part in command], capture_output=True, text=True)
    if result.returncode != 0:
        sys.exit(f"{' '.join(str(part) for part in command)} failed:\n{result.stderr}")
    return result.stdout


def dependencies(binary):
    """The libraries `binary` loads, as its load commands spell them, without its own id."""
    listed = [line.split(" (compatibility")[0].strip()
              for line in run("otool", "-L", binary).splitlines()[1:]]
    own_id = run("otool", "-D", binary).splitlines()[1:]
    return [name for name in listed if name not in own_id]


def is_system(name):
    return name.startswith(SYSTEM_PREFIXES)


def minimum_macos(binary):
    for line in run("otool", "-l", binary).splitlines():
        fields = line.split()
        if fields and fields[0] in ("minos", "version") and fields[1][0].isdigit():
            return fields[1]
    return None


def version_tuple(version):
    return tuple(int(part) for part in version.split("."))


def mach_o_files(tree):
    return sorted([*(tree / "Helpers").iterdir(), *(tree / "Frameworks").iterdir()])


def remove_builder_paths(binary):
    """Drop debug symbols and blank the builder's user name in the paths that remain, such as
    __FILE__ in error messages. The length is kept, so nothing moves. Sign the file afterwards."""
    run("strip", "-S", binary)
    home = str(pathlib.Path.home())
    blanked = f"{pathlib.PurePath(home).parent}/{'x' * len(pathlib.PurePath(home).name)}"
    binary.write_bytes(binary.read_bytes().replace(home.encode(), blanked.encode()))


def problems(tree):
    """Everything that would stop the tree running on another Mac, as sentences."""
    found = []
    if not list((tree / "Helpers").iterdir()):
        found.append("there are no games in Helpers")
    for binary in mach_o_files(tree):
        imports = run("nm", "-u", binary)
        found += [f"{binary.name} imports {symbol}, which macOS {DEPLOYMENT_TARGET} does not have"
                  for symbol in SYMBOLS_NEWER_THAN_TARGET if symbol in imports]
        for name in dependencies(binary):
            bundled = next((name[len(prefix):] for prefix in BUNDLED_PREFIXES
                            if name.startswith(prefix)), None)
            if bundled is None and not is_system(name):
                found.append(f"{binary.name} loads {name}, which only exists on this machine")
            elif bundled is not None and not (tree / "Frameworks" / bundled).is_file():
                found.append(f"{binary.name} loads {bundled}, which is not in the tree")
        if str(pathlib.Path.home()).encode() in binary.read_bytes():
            found.append(f"{binary.name} contains the path of your home folder")
        minimum = minimum_macos(binary)
        if minimum is None or version_tuple(minimum) > version_tuple(DEPLOYMENT_TARGET):
            found.append(f"{binary.name} needs macOS {minimum}, later than {DEPLOYMENT_TARGET}")
        if "arm64" not in run("lipo", "-archs", binary).split():
            found.append(f"{binary.name} has no arm64 code")
        if subprocess.run(["codesign", "--verify", "--strict", str(binary)],
                          capture_output=True).returncode != 0:
            found.append(f"{binary.name} has no valid signature, so Apple Silicon will kill it")
    return found


def package(games, replacements, out):
    """Copy `games` ({name: path}) and their libraries into `out`. `replacements` maps the leaf name
    of a library a binary was linked against to the file to bundle in its place."""
    helpers, frameworks = out / "Helpers", out / "Frameworks"
    helpers.mkdir(parents=True)
    frameworks.mkdir()
    pending = []
    for name, source in games.items():
        shutil.copy2(source, helpers / name)
        pending.append((helpers / name, BUNDLED_PREFIXES[0]))
    while pending:
        binary, prefix = pending.pop()
        binary.chmod(0o755)
        changes = []
        for name in dependencies(binary):
            if is_system(name):
                continue
            library = replacements.get(pathlib.PurePath(name).name, pathlib.Path(name))
            bundled = frameworks / library.name
            if not bundled.exists():
                if not library.is_file():
                    sys.exit(f"{binary.name} needs {library}, which does not exist")
                shutil.copy2(library.resolve(), bundled)
                pending.append((bundled, BUNDLED_PREFIXES[1]))
            changes += ["-change", name, prefix + library.name]
        if binary.parent == frameworks:
            changes += ["-id", "@rpath/" + binary.name]
        if changes:
            run("install_name_tool", *changes, binary)
        # After the load commands above, which also hold the builder's paths.
        remove_builder_paths(binary)
        # All of that invalidates the signature, and Apple Silicon runs nothing unsigned.
        run("codesign", "--force", "--sign", "-", binary)


def copy_shaders(build_dirs, out):
    """One copy serves both games; that only holds while their builds compile the same shaders."""
    compiled = [{path.name: path.read_bytes()
                 for path in (build_dir / "generated/spike-shaders").glob("*.spv")}
                for build_dir in build_dirs]
    if not compiled[0] or any(shaders != compiled[0] for shaders in compiled):
        sys.exit("the builds have no shaders, or different ones; rebuild both from one commit")
    destination = out / "Resources/Shaders"
    destination.mkdir(parents=True)
    for name, contents in compiled[0].items():
        (destination / name).write_bytes(contents)


def copy_licenses(out):
    licenses = out / "Resources/Licenses"
    licenses.mkdir(parents=True)
    for name, source in LICENSES.items():
        shutil.copyfile(source, licenses / name)
    (licenses / "SOURCES.txt").write_text(SOURCES.format(
        ffmpeg=(FFMPEG_BUILD / "RELEASE").read_text().strip(),
        openal=run("git", "-C", OPENAL_SOURCE, "rev-parse", "HEAD").strip(),
        moltenvk=MOLTENVK_VERSION))


def report(tree):
    found = problems(tree)
    for problem in found:
        print(f"FAIL: {problem}")
    if not found:
        print(f"OK: {len(mach_o_files(tree))} binaries need only macOS {DEPLOYMENT_TARGET} and "
              "each other")
    return 1 if found else 0


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--zerohour", type=pathlib.Path, metavar="BUILD_DIR")
    parser.add_argument("--generals", type=pathlib.Path, metavar="BUILD_DIR")
    parser.add_argument("--openal", type=pathlib.Path, default=DEFAULT_OPENAL)
    parser.add_argument("--moltenvk", type=pathlib.Path, default=DEFAULT_MOLTENVK)
    parser.add_argument("--out", type=pathlib.Path)
    parser.add_argument("--check", type=pathlib.Path, metavar="TREE")
    args = parser.parse_args()
    if args.check:
        return report(args.check)
    if not (args.zerohour and args.generals and args.out):
        parser.error("--zerohour, --generals and --out are required")
    if args.out.exists():
        sys.exit(f"{args.out} already exists; remove it or choose another --out")

    if MOLTENVK_VERSION.encode() not in args.moltenvk.read_bytes():
        sys.exit(f"{args.moltenvk} is not MoltenVK {MOLTENVK_VERSION}, the version tested; test "
                 "the new one, then change MOLTENVK_VERSION")
    build_dirs = {"zerohour": args.zerohour, "generals": args.generals}
    package({name: build_dir / "native_strict_link" for name, build_dir in build_dirs.items()},
            {"libopenal.1.dylib": args.openal, "libvulkan.1.dylib": args.moltenvk}, args.out)
    copy_shaders(build_dirs.values(), args.out)
    copy_licenses(args.out)
    return report(args.out)


if __name__ == "__main__":
    sys.exit(main())
