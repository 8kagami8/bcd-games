/* madeira-bcd: a slow scan that ground through the hole iOS refuses below the app
 * image is not pressure.
 *
 * A bottom-up scan from 0x100000000 first tries the free-looking range below the
 * app image, which iOS refuses (ENOMEM, "FREE hole ... iOS REFUSED A FREE
 * ADDRESS"). That range is as large as ASLR made it: with the image high
 * (address-map=[0x104d54000,...), 4 of 11 Rift Apart launches) one such scan cost
 * 1398 tries and latched ios_va_pressure 0.4 s after start, while the furniture
 * census said free=7645 MB. The steer valve then sent every 32 MB-1 GB
 * reservation into the FEX band, which the swap tier never backs: 2.9 GB more
 * anonymous memory and 1.0-1.4 GB more compressed (build 556, log 13:23:04),
 * and A/B runs that differ by launch.
 *
 * MADEIRA_VA_PRESSURE_GAP_OK=1: a scan that SUCCEEDED and whose first refusal was
 * ENOMEM below the guest band (0x7000000000) does not latch. A failed scan, and
 * grinding inside the band (EEXIST, occupied), latch as before. Default off.
 * Used by virtual_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_VA_PRESSURE_H
#define IOS_VA_PRESSURE_H

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

static int ios_va_pressure_low_hole( const void *ptr, const void *fail_addr, int fail_errno )
{
    static int enabled = -1;
    static unsigned said;
    if (enabled < 0)
    {
        /* 1: a slow address-space scan that succeeded after grinding through the
         * hole iOS refuses below the app image does not mark the address space as
         * under pressure (which steers big reservations out of the swap tier's
         * reach). For Ratchet & Clank: Rift Apart. Default off. */
        const char *s = getenv( "MADEIRA_VA_PRESSURE_GAP_OK" );
        enabled = (s && *s == '1') ? 1 : 0;
    }
    if (!enabled || !ptr || !fail_addr || fail_errno != ENOMEM) return 0;
    if ((uintptr_t)fail_addr >= 0x7000000000ull) return 0;
    if (said++ < 8)
        dprintf( 2, "[va-pressure] madeira-bcd: not latched -- the scan succeeded and its first refusal was the "
                    "hole below the app image (%p, ENOMEM; MADEIRA_VA_PRESSURE_GAP_OK)\n", fail_addr );
    return 1;
}

#endif
