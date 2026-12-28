/* Whether a section base and zero_bits match: NtMapViewOfSection refuses a pair that does not (STATUS_INVALID_PARAMETER_4).
 * Used by virtual_ios.c; tested by tests/swift (MadeiraNtdllTests).
 *
 * madeira-bcd (round 620): a 32-bit program's explicit base arrives window-biased (guest 0x50000000 is
 * <window base> + 0x50000000) with wow64's zero_bits 0xffffffff, so a test of the address as it arrives refuses EVERY explicit base
 * in a WoW64 window with STATUS_INVALID_PARAMETER_4 (c00000f2). DirectPlay's dplayx maps its static data at
 * 0x50000000 and retries without a base only on ERROR_INVALID_ADDRESS (487), so it gave up ("unable to map static
 * data into process memory space (87)") and read through NULL: Requiem: Avenging Angel (EDZH2K, build 614),
 * Hotline Miami (15HRX1, build 580); StarCraft (TS5WR4) hit the same refusal. The test uses the guest address
 * for a base inside this process's own window, as Windows sees it. The
 * mapping itself still goes through virtual_map_section, whose window limits refuse a range that does not fit
 * (STATUS_CONFLICTING_ADDRESSES, the answer dplayx falls back on). */
#ifndef IOS_ZERO_BITS_H
#define IOS_ZERO_BITS_H

#include <stdint.h>

/* window: the base of the 4 GB window the address is judged in, 0 for none (a 64-bit program, another process). zero_bits: a number of
 * high bits below 32, else a mask of the bits the address may have. */
static inline int ios_zero_bits_match( uintptr_t addr, uintptr_t window, uintptr_t zero_bits )
{
    if (window && addr >= window && addr - window < 0x100000000ull /* IOS_WOW_WINDOW_SIZE */) addr -= window;
    if (!zero_bits) return 1;
    if (zero_bits < 32) return !(addr >> (32 - zero_bits));
    return !(addr & ~zero_bits);
}

#endif
