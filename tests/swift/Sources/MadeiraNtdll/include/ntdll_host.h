// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

#ifndef NTDLL_HOST_H
#define NTDLL_HOST_H

#include <stdint.h>

/* ios_hint_storm.h. The state of one thread; `refused`: a request that can never succeed was refused; `success`: a request succeeded. */
typedef struct ios_hint_storm hint_storm;
unsigned int hint_storm_parse( const char *value );
hint_storm *hint_storm_new(void);
void hint_storm_free( hint_storm *storm );
int hint_storm_note( hint_storm *storm, int refused, int success, unsigned long long size, unsigned int limit );

/* ios_thr_isolate.h. The number of DLL names in the key's value, and whether the value lists a module. */
int thr_isolate_count( const char *value );
int thr_isolate_lists( const char *value, const char *module );

/* ios_zero_bits.h. `window`: the base of the 32-bit program's window, 0 for none. */
int zero_bits_match( uintptr_t address, uintptr_t window, uintptr_t zero_bits );

/* ios_refusals.h. */
int low_reserve_taken( unsigned int status, unsigned long wanted, unsigned int type );
int apc_context_refused( unsigned int flags );

/* ios_dualstack_opt.h: setsockopt and getsockopt of an IPPROTO_IP option; `plain`: the host's own setsockopt, without the header. */
int plain_set_option( int fd, int option, const void *value, unsigned int size );
int host_set_option( int fd, int option, const void *value, unsigned int size );
int host_get_option( int fd, int option, int *value );

#endif
