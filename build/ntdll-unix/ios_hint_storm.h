/* madeira-bcd (round 626, agent U2 S5; Spelunky 2 ZR4NTC, 9BHTK8 build 623 and 8 archive logs 574-623, all iPad16,3): from fmod.dll on, one
 * thread asks again and again for a 32 MB reservation hinted at a random address in the top TiB of an 8 TiB space; BCD's address map
 * ends at 0x8000000000, so every request is refused (c0000018, up to 225 million times) and the game's main thread never leaves the
 * loop. env.MADEIRA_HINT_STORM_N = N (0, the default: off; 256..65536): after N consecutive refusals on one thread of reservations of
 * the same size hinted above the map's end (a request that can never succeed here), such a request is served without its hint. A
 * success of the thread's own resets the count; a served request does not (the storm goes on being served).
 * Used by NtAllocateVirtualMemory (virtual_ios.c); tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_HINT_STORM_H
#define IOS_HINT_STORM_H

struct ios_hint_storm { unsigned long long size; unsigned int n; };

static unsigned int ios_hint_storm_parse( const char *s )
{
    unsigned long v;
    char *end;
    if (!s || !*s) return 0;
    v = strtoul( s, &end, 10 );
    return (*end || v < 256 || v > 65536) ? 0 : (unsigned int)v;
}

/* refused: the request was one that can never succeed here (hinted above the map's end, a reservation, refused); 1: serve it */
static int ios_hint_storm_note( struct ios_hint_storm *hs, int refused, int success, unsigned long long size, unsigned int limit )
{
    if (success) { hs->n = 0; hs->size = 0; return 0; }
    if (!refused) return 0;
    if (hs->size != size) { hs->size = size; hs->n = 0; }
    if (hs->n < 0xffffffffu) hs->n++;
    return hs->n >= limit;
}

#endif
