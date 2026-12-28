#!/usr/bin/env bash
# Build OpenAL Soft for the packaged macOS games. Homebrew's bottle only runs on the macOS version
# it was built for; this one runs on the version scripts/package-macos-games.py targets.
# See docs/porting/macos-app-package.md.
#
#   scripts/build-macos-app-openal.sh [output dir, default build/macos-app-libs]
set -euo pipefail

repo_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
output_dir="${1:-$repo_root/build/macos-app-libs}"
# The version the macOS guide's Homebrew setup was played on.
openal_tag=1.25.2
openal_commit=b2c48f7718ef3fcf67921a8b6534c4914e328970
source_dir="$output_dir/openal-src"
deployment_target=$(sed -nE 's/^DEPLOYMENT_TARGET = "([0-9.]+)"$/\1/p' \
    "$repo_root/scripts/package-macos-games.py")
: "${deployment_target:?not found in scripts/package-macos-games.py}"

mkdir -p "$output_dir"
if [ ! -d "$source_dir/.git" ]; then
    git -c advice.detachedHead=false clone -q --depth 1 -b "$openal_tag" \
        https://github.com/kcat/openal-soft.git "$source_dir"
fi
if [ "$(git -C "$source_dir" rev-parse HEAD)" != "$openal_commit" ]; then
    echo "$source_dir is not OpenAL Soft $openal_tag ($openal_commit); delete it and run this again" >&2
    exit 1
fi
# HAVE_WFUNCTION_EFFECTS=OFF: with it, 1.25.2 turns two of its own CoreAudio warnings into errors.
cmake -S "$source_dir" -B "$output_dir/openal-build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_OSX_DEPLOYMENT_TARGET="$deployment_target" -DCMAKE_OSX_ARCHITECTURES=arm64 \
    -DALSOFT_UTILS=OFF -DALSOFT_EXAMPLES=OFF -DALSOFT_TESTS=OFF -DALSOFT_REQUIRE_COREAUDIO=ON \
    -DHAVE_WFUNCTION_EFFECTS=OFF -DCMAKE_INSTALL_PREFIX="$output_dir/openal" > /dev/null
cmake --build "$output_dir/openal-build" --parallel "${JOBS:-4}" --target install > /dev/null
echo "$output_dir/openal/lib/libopenal.1.dylib"
