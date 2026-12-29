#!/usr/bin/env python3
"""Check that charconv_compat's float parser gives std::from_chars' answer, bit for bit.

Before macOS 26 Apple's libc++ has no std::from_chars for float, so the packaged games, built for
macOS 14, read every decimal in the INI files with Dependencies/Utility/Utility/charconv_compat.h
instead. A different last bit would be a different unit statistic and a replay out of sync. This
compares the two on edge cases and random decimals: value bits, error code and where parsing
stopped. It needs macOS 26, which has both.

    python3 scripts/macos-from-chars-test.py
"""

import pathlib
import platform
import subprocess
import sys
import tempfile

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = REPO_ROOT / "Dependencies/Utility/tests/from_chars_test.cpp"


def main():
    if sys.platform != "darwin":
        sys.exit("this test compares against Apple's libc++ and needs macOS")
    if int(platform.mac_ver()[0].split(".")[0]) < 26:
        print("SKIP: std::from_chars for float needs macOS 26; the comparison is UNVERIFIED here")
        return 0
    with tempfile.TemporaryDirectory(prefix="macos-from-chars-") as scratch:
        binary = pathlib.Path(scratch) / "from_chars_test"
        subprocess.run(["clang++", "-std=c++20", "-O2", "-Wall", "-Wextra",
                        "-mmacosx-version-min=26.0", f"-I{REPO_ROOT / 'Dependencies/Utility'}",
                        str(SOURCE), "-o", str(binary)], check=True)
        return subprocess.run([str(binary)]).returncode


if __name__ == "__main__":
    sys.exit(main())
