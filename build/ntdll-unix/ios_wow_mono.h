/* The Mono runtimes that make a 32-bit window's RWX memory plain: the name of a mapped image, and env.MADEIRA_WOW_UNITY_PLAIN.
 * Used by virtual_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_WOW_MONO_H
#define IOS_WOW_MONO_H

#include <stddef.h>
#include <stdlib.h>
#include <string.h>

/* madeira-bcd (round 624, agent D2 S4b): the last component of an image path (`len` UTF-16 units) equals `want` (ASCII, lower case), any case. */
static int ios_image_path_named( const unsigned short *path, size_t len, const char *want )
{
    size_t n = strlen( want ), i;
    const unsigned short *name;

    if (!path || len < n) return 0;
    name = path + len - n;
    if (len > n && name[-1] != '\\' && name[-1] != '/') return 0;
    for (i = 0; i < n; i++)
    {
        unsigned short c = name[i];
        if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
        if (c != (unsigned char)want[i]) return 0;
    }
    return 1;
}

/* madeira-bcd (round 624, agent D2 S4b; From the Darkness PA7PQB and 8 archive logs of 32-bit Unity games: 92,000 emulated stores a
 * second, 2.2 FPS): a Unity game runs its own Mono (mono-2.0-bdwgc.dll, or mono.dll in older Unity), not Wine Mono, so the default
 * "plain once Mono is mapped" never applied to it. env.MADEIRA_WOW_UNITY_PLAIN = 1 counts those two as a Mono runtime as well.
 * Unset (or anything else): only Wine Mono, as before. Read once. */
static int ios_wow_unity_plain(void)
{
    static int cached = -1;
    if (cached < 0)
    {
        const char *s = getenv( "MADEIRA_WOW_UNITY_PLAIN" );
        cached = s && s[0] == '1' && !s[1];
    }
    return cached;
}

#endif
