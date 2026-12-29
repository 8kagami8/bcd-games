/* madeira-bcd: env.MADEIRA_CAGE_RELEASE = 2 -- do not reserve the holdback at boot.
 *
 * Mode 1 hands the holdback to WINE when the band runs out: it stays mapped,
 * as a Wine reserved area, so only Wine's views can use it. The Last of Us
 * Part I (build 650, the owner's start of 2026-11-10 09:05, the line by hand)
 * filled the rest of the band while loading its first level: the holdback was
 * handed over at 1:10 for a 16 MB view, and three seconds later the host's own
 * allocator had no room left ("NSMallocException ... attempt to allocate
 * object of class 'AGXG18PFamilyBuffer' failed"; [window] free=518 MB in the
 * whole map a minute in). Wine's band and the host both grow there, and only
 * the kernel can share a hole between them. With 2 the 8 GB is never held:
 * the kernel places Wine's views and the host's allocations in it from the
 * start, as before ml433. For a 64-bit game that never asks for a V8 cage
 * (no Chromium in the session); a Chromium helper's 8 GB-aligned cage ask then
 * finds no 8 GB hole. The first host page stays held: a 32-bit guest window at
 * 0x7100000000 borrows its overrun guard from it (ios_wow_window_try).
 * Used by virtual_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_CAGE_RELEASE_H
#define IOS_CAGE_RELEASE_H

#include <stdlib.h>

static int ios_cage_boot_skip( void )
{
    /* 1: when the guest band is exhausted, hand the unclaimed 8 GB V8 cage
     * holdback to it (set by the app for a BCD Dock session). 2: never hold the
     * 8 GB, so Wine and the host share it from the start (a 64-bit game that
     * starts no Chromium). Off otherwise. */
    const char *e = getenv( "MADEIRA_CAGE_RELEASE" );
    return e && e[0] == '2' && !e[1];
}

#endif
