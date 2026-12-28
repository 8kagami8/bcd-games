// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// Decisions of build/ntdll-unix that need nothing of the engine, built for the Mac from the headers the app uses.

#include <errno.h>
#include <netinet/in.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>

#include "ntdll_host.h"
#include "../../../../build/ntdll-unix/ios_hint_storm.h"
#include "../../../../build/ntdll-unix/ios_thr_isolate.h"
#include "../../../../build/ntdll-unix/ios_zero_bits.h"
#include "../../../../build/ntdll-unix/ios_refusals.h"

/* The pull request workflow runs macOS on a Linux kernel, whose IPv6 sockets take IPv4 options. It sets BCD_TEST_LINUX_SOCKETS=1, and
 * these two then refuse such an option as a Mac's kernel does. Without it, on a Mac, the refusal is the kernel's own. */
static int refused_by_mac( int fd, int level )
{
    const char *linux_sockets = getenv( "BCD_TEST_LINUX_SOCKETS" );
    struct sockaddr_storage addr;
    socklen_t len = sizeof(addr);

    if (!linux_sockets || strcmp( linux_sockets, "1" ) || level != IPPROTO_IP) return 0;
    return !getsockname( fd, (struct sockaddr *)&addr, &len ) && addr.ss_family == AF_INET6;
}

static int host_setsockopt( int fd, int level, int option, const void *value, socklen_t size )
{
    if (!refused_by_mac( fd, level )) return setsockopt( fd, level, option, value, size );
    errno = EINVAL;
    return -1;
}

static int host_getsockopt( int fd, int level, int option, void *value, socklen_t *size )
{
    if (!refused_by_mac( fd, level )) return getsockopt( fd, level, option, value, size );
    errno = EINVAL;
    return -1;
}

#define setsockopt host_setsockopt
#define getsockopt host_getsockopt
#include "../../../../build/ntdll-unix/ios_dualstack_opt.h"
#undef setsockopt
#undef getsockopt

unsigned int hint_storm_parse( const char *value ) { return ios_hint_storm_parse( value ); }
hint_storm *hint_storm_new(void) { return calloc( 1, sizeof(hint_storm) ); }
void hint_storm_free( hint_storm *storm ) { free( storm ); }

int hint_storm_note( hint_storm *storm, int refused, int success, unsigned long long size, unsigned int limit )
{
    return ios_hint_storm_note( storm, refused, success, size, limit );
}

int thr_isolate_count( const char *value )
{
    char list[IOS_THR_ISOLATE_MAX][65];

    return ios_thr_isolate_parse( value, list, IOS_THR_ISOLATE_MAX );
}

int thr_isolate_lists( const char *value, const char *module )
{
    char list[IOS_THR_ISOLATE_MAX][65];

    return ios_thr_isolate_match( module, list, ios_thr_isolate_parse( value, list, IOS_THR_ISOLATE_MAX ) );
}

int zero_bits_match( uintptr_t address, uintptr_t window, uintptr_t zero_bits ) { return ios_zero_bits_match( address, window, zero_bits ); }

int low_reserve_taken( unsigned int status, unsigned long wanted, unsigned int type ) { return ios_low_reserve_taken( status, wanted, type ); }
int apc_context_refused( unsigned int flags ) { return ios_apc_context_refused( flags ); }

int plain_set_option( int fd, int option, const void *value, unsigned int size ) { return host_setsockopt( fd, IPPROTO_IP, option, value, size ); }
int host_set_option( int fd, int option, const void *value, unsigned int size ) { return ios_host_setsockopt( fd, IPPROTO_IP, option, value, size ); }

int host_get_option( int fd, int option, int *value )
{
    socklen_t len = sizeof(*value);

    return ios_host_getsockopt( fd, IPPROTO_IP, option, value, &len );
}
