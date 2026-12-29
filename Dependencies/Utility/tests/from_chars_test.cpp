// Driven by scripts/macos-from-chars-test.py, which says what it proves.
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
