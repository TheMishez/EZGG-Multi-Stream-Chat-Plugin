#pragma once
// Included before everything else (/FI). Qt 6.6, which OBS 30 uses, calls
// stdext::make_checked_array_iterator; newer MSVC standard libraries removed
// it. A plain pointer does the same job.
#if defined(_MSC_VER) && _MSC_VER >= 1950
#include <cstddef>
namespace stdext {
template<class T> inline T make_checked_array_iterator(T ptr, std::size_t, std::size_t = 0)
{
	return ptr;
}
} // namespace stdext
#endif
