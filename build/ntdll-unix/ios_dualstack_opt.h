/*
 * IPv4 socket options on an IPv6 socket
 *
 * Copyright 2026 prsloan (highball-engine), camhoc (Madeira)
 *
 * This library is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 */
/* Windows applies an IPv4 option set on an IPv6 socket to its IPv4 traffic. iOS refuses IP_DONTFRAG, IP_TTL, IP_MULTICAST_TTL and
 * IP_MULTICAST_LOOP there with EINVAL, and a game that checks (Forza Horizon 6, before matchmaking) closes its socket. The IPv6
 * option with the same meaning is used instead; it reaches the IPv4-mapped traffic too. Only after a refusal, so a call the host
 * takes never gets here. env.MADEIRA_DUALSTACK_IPV4 = 0: the refusal goes back to the game.
 * After highball-engine patches-arm64/0059 by prsloan (gauthierpiarrette/highball-engine, LGPL-2.1-or-later).
 * Used by socket_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_DUALSTACK_OPT_H
#define IOS_DUALSTACK_OPT_H

#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <netinet/in.h>

#if defined(__APPLE__) && !defined(IPV6_DONTFRAG)
#define IPV6_DONTFRAG 62   /* <netinet6/in6.h> shows it only with __APPLE_USE_RFC_3542, which a Clang module does not see */
#endif

static int ios_dualstack_option( int fd, int level, int option )
{
    struct sockaddr_storage addr;
    socklen_t len = sizeof(addr);
    static int logged;
    const char *e;
    int ret = -1;

    if (level != IPPROTO_IP) return -1;
#if defined(IP_DONTFRAG) && defined(IPV6_DONTFRAG)
    if (option == IP_DONTFRAG) ret = IPV6_DONTFRAG;
#endif
    if (option == IP_TTL) ret = IPV6_UNICAST_HOPS;
    if (option == IP_MULTICAST_TTL) ret = IPV6_MULTICAST_HOPS;
    if (option == IP_MULTICAST_LOOP) ret = IPV6_MULTICAST_LOOP;
    if (ret == -1 || getsockname( fd, (struct sockaddr *)&addr, &len ) || addr.ss_family != AF_INET6) return -1;
    if ((e = getenv( "MADEIRA_DUALSTACK_IPV4" )) && e[0] == '0' && !e[1]) return -1;
    if (!logged++) fprintf( stderr, "[dualstack-ipv4] an IPv4 option on an IPv6 socket goes to its IPv6 option (%d)\n", option );
    return ret;
}

static int ios_host_setsockopt( int fd, int level, int option, const void *optval, socklen_t optlen )
{
    int option6, value, ret = setsockopt( fd, level, option, optval, optlen );

    if (!ret || errno != EINVAL || !optlen) return ret;
    if ((option6 = ios_dualstack_option( fd, level, option )) == -1)
    {
        errno = EINVAL;
        return ret;
    }
    if (optlen >= sizeof(value)) memcpy( &value, optval, sizeof(value) );
    else value = *(const unsigned char *)optval;
    return setsockopt( fd, IPPROTO_IPV6, option6, &value, sizeof(value) );
}

static int ios_host_getsockopt( int fd, int level, int option, void *optval, socklen_t *optlen )
{
    int option6, value = 0, ret = getsockopt( fd, level, option, optval, optlen );
    socklen_t len = sizeof(value);

    if (!ret || errno != EINVAL || !*optlen) return ret;
    if ((option6 = ios_dualstack_option( fd, level, option )) == -1)
    {
        errno = EINVAL;
        return ret;
    }
    if ((ret = getsockopt( fd, IPPROTO_IPV6, option6, &value, &len ))) return ret;
    if (value < 0) value = option6 == IPV6_MULTICAST_HOPS ? 1 : 64;   /* never set: Windows gives the value in use */
    if (*optlen >= sizeof(value))
    {
        memcpy( optval, &value, sizeof(value) );
        *optlen = sizeof(value);
    }
    else
    {
        *(unsigned char *)optval = value;
        *optlen = 1;
    }
    return 0;
}

#endif
