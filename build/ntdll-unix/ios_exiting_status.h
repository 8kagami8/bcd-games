/* madeira-bcd (round 630, agent T1 S30; Marvel's Spider-Man Remastered and Miles Morales 569HA2, Palworld QW0FG6, RoboCop 5SM9M3,
 * Ride TC2KZ9): ExitProcess's first step, NtTerminateProcess( NULL, code ), names the status the process chose. When its DLL shutdown
 * then faults in a storm and the storm breaker ends the process (signal_arm64_ios.c ios_storm_end_child_only), that status is the
 * one reported, not c0000005: the Dock then sees the game end as it chose to, and the app no longer reads a quit as a crash.
 * Used by process_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_EXITING_STATUS_H
#define IOS_EXITING_STATUS_H

#include <stddef.h>

/* The last eight processes that called ExitProcess, by PEB. */
struct ios_exiting_table { struct { void *peb; int code; } slot[8]; unsigned int next; };

static void ios_exiting_record( struct ios_exiting_table *table, void *peb, int code )
{
    unsigned int i = __atomic_fetch_add( &table->next, 1, __ATOMIC_RELAXED ) % 8;
    __atomic_store_n( &table->slot[i].peb, NULL, __ATOMIC_RELEASE );
    __atomic_store_n( &table->slot[i].code, code, __ATOMIC_RELEASE );
    __atomic_store_n( &table->slot[i].peb, peb, __ATOMIC_RELEASE );
}

/* 1 and the status the process gave ExitProcess, if it is exiting; 0 otherwise. */
static int ios_exiting_find( struct ios_exiting_table *table, void *peb, int *code )
{
    unsigned int i;
    for (i = 0; peb && i < 8; i++)
    {
        if (__atomic_load_n( &table->slot[i].peb, __ATOMIC_ACQUIRE ) != peb) continue;
        *code = __atomic_load_n( &table->slot[i].code, __ATOMIC_ACQUIRE );
        return 1;
    }
    return 0;
}

#endif
