/* madeira-bcd: an access beside a guard page.
 *
 * A host page is 16 KB, a guest page 4 KB. A guard bit on one committed guest page makes the whole host page PROT_NONE, so an access to
 * another guest page of it, which has no guard, faulted too and was taken for the guard page's: STATUS_GUARD_PAGE_VIOLATION (0x80000001).
 * Windows lets such an access through. Half-Life 2 (vprot 0x23,0x31,0x27,0x27) stopped that way at tier0; Chromium up to 2013 puts a
 * guard page in front of its allocator's records and in every page of compiled script, always beside data in use, and could not start
 * (Wizard101's launcher, Half-Life 2: Update).
 *
 * env.MADEIRA_GUARD_NEIGHBOUR_PASS: unset, on for 32-bit programs; 1, for 64-bit programs too; anything else, off. Read once.
 * Used by virtual_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_GUARD_NEIGHBOUR_H
#define IOS_GUARD_NEIGHBOUR_H

#include <stdlib.h>

/* `guarded`, `committed`: the guest page touched, not the host page; `wow`: it is in a 32-bit program's window. */
static int ios_guard_is_neighbour( int guarded, int committed, int wow )
{
    static int mode = -1;   /* 0: off, 1: every program, 2: 32-bit programs */

    if (mode < 0)
    {
        const char *e = getenv( "MADEIRA_GUARD_NEIGHBOUR_PASS" );
        mode = !e || !e[0] ? 2 : e[0] == '1' && !e[1];
    }
    if (!mode || (mode == 2 && !wow)) return 0;
    return !guarded && committed;
}

#endif
