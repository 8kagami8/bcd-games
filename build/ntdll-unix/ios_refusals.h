// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright 2026 camhoc (Madeira)
/* Answers that .NET tests for at its start. Used by virtual_ios.c and thread_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_REFUSALS_H
#define IOS_REFUSALS_H

#include <stdlib.h>

/* On unless the variable is "0". */
static inline int ios_refusal_on( const char *name )
{
    const char *e = getenv( name );
    return !(e && e[0] == '0' && !e[1]);
}

/* Nothing below 4 GB can be mapped in an iOS app (its __PAGEZERO), and the kernel refuses such an address with an error that
 * became STATUS_NO_MEMORY. On Windows an address that can't be had is STATUS_CONFLICTING_ADDRESSES (ERROR_INVALID_ADDRESS).
 * .NET's Satori garbage collector tries one fixed address after another, starting at 0x40000000, and goes on only after
 * that answer; "no memory" ends the program (s&box: "GC heap initialization failed with error 0x8007000E").
 * Off: env.MADEIRA_LOW_RESERVE_TAKEN = 0. */
static inline int ios_low_reserve_taken( unsigned int status, unsigned long wanted, unsigned int type )
{
    if (status != 0xc0000017 /* STATUS_NO_MEMORY */ || !(type & 0x2000 /* MEM_RESERVE */)) return 0;
    if (wanted < 0x10000 || wanted >= 0x100000000ul) return 0;
    return ios_refusal_on( "MADEIRA_LOW_RESERVE_TAKEN" );
}

/* With QUEUE_USER_APC_CALLBACK_DATA_CONTEXT the callback gets a structure that names the interrupted context in place of arg2.
 * call_user_apc_dispatcher on ARM64 doesn't make one, so the callback read arg2 as a pointer (.NET's ApcActivationCallbackStub:
 * access violation at 0). Windows versions without the flag refuse the call, and .NET tests for that at the start and uses its
 * older way. Off: env.MADEIRA_APC_CONTEXT_REFUSE = 0. */
static inline int ios_apc_context_refused( unsigned int flags )
{
    return (flags & 0x10000 /* QUEUE_USER_APC_CALLBACK_DATA_CONTEXT */) && ios_refusal_on( "MADEIRA_APC_CONTEXT_REFUSE" );
}

#endif
