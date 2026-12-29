/*
**	Command & Conquer Generals Zero Hour(tm)
**	Copyright 2026 TheSuperHackers
**
**	This program is free software: you can redistribute it and/or modify
**	it under the terms of the GNU General Public License as published by
**	the Free Software Foundation, either version 3 of the License, or
**	(at your option) any later version.
**
**	This program is distributed in the hope that it will be useful,
**	but WITHOUT ANY WARRANTY; without even the implied warranty of
**	MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
**	GNU General Public License for more details.
**
**	You should have received a copy of the GNU General Public License
**	along with this program.  If not, see <http://www.gnu.org/licenses/>.
*/

// std::from_chars, including float before macOS 26, where Apple's libc++ has none to link against.
#pragma once

#include <charconv>

#ifdef __APPLE__
#include <Availability.h>
#include <errno.h>
#include <math.h>
#include <stdlib.h>
#include <string>
#include <xlocale.h>
#endif

namespace charconv_compat
{

#ifdef __APPLE__

// Both strtof() and std::from_chars() round correctly, so the value is the same bit for bit.
// scripts/macos-from-chars-test.py compares the two.
inline std::from_chars_result float_from_chars(const char *first, const char *last, float &value)
{
	// strtof() accepts these prefixes and std::from_chars() does not.
	const char *digits = (first != last && *first == '-') ? first + 1 : first;
	const bool startsNumber = digits != last
		&& ((*digits >= '0' && *digits <= '9') || *digits == '.' || (*digits | 0x20) == 'i' || (*digits | 0x20) == 'n');
	if (!startsNumber)
		return { first, std::errc::invalid_argument };
	if (last - digits >= 2 && digits[0] == '0' && (digits[1] | 0x20) == 'x')
		last = digits + 1;

	const std::string text(first, last);
	char *end = nullptr;
	const int savedErrno = errno;
	errno = 0;
	const float parsed = strtof_l(text.c_str(), &end, LC_C_LOCALE);
	const bool outOfRange = errno == ERANGE && (parsed == 0.0f || isinf(parsed));
	errno = savedErrno;

	const char *stop = first + (end - text.c_str());
	if (stop == first)
		return { first, std::errc::invalid_argument };
	value = parsed;
	return { stop, outOfRange ? std::errc::result_out_of_range : std::errc{} };
}

#endif

template <typename Type>
std::from_chars_result from_chars(const char *first, const char *last, Type &value)
{
	return std::from_chars(first, last, value);
}

#if defined(__APPLE__) && __MAC_OS_X_VERSION_MIN_REQUIRED < 260000
template <>
inline std::from_chars_result from_chars<float>(const char *first, const char *last, float &value)
{
	return float_from_chars(first, last, value);
}
#endif

}	// namespace charconv_compat
