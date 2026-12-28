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
SOURCE = r"""
#include "Utility/charconv_compat.h"
#include <cstdio>
#include <cstring>
#include <random>
#include <string>

static int failures = 0;

static void compare(const std::string &text)
{
	float expected = 123.0f, actual = 123.0f;
	const char *first = text.data(), *last = first + text.size();
	const auto want = std::from_chars(first, last, expected);
	const auto got = charconv_compat::float_from_chars(first, last, actual);
	if (want.ec != got.ec || want.ptr != got.ptr || std::memcmp(&expected, &actual, 4) != 0)
	{
		if (++failures <= 20)
			std::printf("FAIL '%s': std %a ec %d at %td, compat %a ec %d at %td\n", text.c_str(),
				expected, int(want.ec), want.ptr - first, actual, int(got.ec), got.ptr - first);
	}
}

int main()
{
	const char *edges[] = { "", "-", "+1", " 1", "0", "-0", "0.0", ".5", "5.", "-.5", ".", "1e", "1e+",
		"1e5", "1E-5", "1e400", "-1e400", "1e-400", "1e-45", "1e-46", "1.17549435e-38", "3.4028235e38",
		"3.4028236e38", "0x10", "-0x1p3", "0X", "1.5f", "50%", "1.0;", "1,5", "inf", "-inf", "infinity",
		"nan", "-nan", "i", "n", "none", "0.1", "16777217", "0.30000001192092896", "--1", "-+1", "1 2" };
	for (const char *edge : edges)
		compare(edge);

	std::mt19937_64 random(20261227);
	const int count = 3000000;
	for (int i = 0; i < count; ++i)
	{
		char text[64];
		const unsigned long long whole = random() >> (random() % 64);
		switch (i % 3)
		{
		case 0: std::snprintf(text, sizeof(text), "%llu.%0*llu", whole % 100000, int(1 + random() % 6), random() % 1000); break;
		case 1: std::snprintf(text, sizeof(text), "-0.%llu", whole); break;
		default: std::snprintf(text, sizeof(text), "%llu.%llue%d", whole % 1000, whole, int(random() % 100) - 50); break;
		}
		compare(text);
	}
	std::printf("%d failure(s) in %d random decimals and %zu edge cases\n", failures, count, sizeof(edges) / sizeof(*edges));
	return failures == 0 ? 0 : 1;
}
"""


def main():
    if sys.platform != "darwin":
        sys.exit("this test compares against Apple's libc++ and needs macOS")
    if int(platform.mac_ver()[0].split(".")[0]) < 26:
        print("SKIP: std::from_chars for float needs macOS 26; the comparison is UNVERIFIED here")
        return 0
    with tempfile.TemporaryDirectory(prefix="macos-from-chars-") as scratch:
        source = pathlib.Path(scratch) / "from_chars_test.cpp"
        binary = pathlib.Path(scratch) / "from_chars_test"
        source.write_text(SOURCE)
        subprocess.run(["clang++", "-std=c++20", "-O2", "-Wall", "-Wextra",
                        "-mmacosx-version-min=26.0", f"-I{REPO_ROOT / 'Dependencies/Utility'}",
                        str(source), "-o", str(binary)], check=True)
        return subprocess.run([str(binary)]).returncode


if __name__ == "__main__":
    sys.exit(main())
