/* The exit code of a process that ends with an NTSTATUS. Used by thread_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_EXIT_CODE_H
#define IOS_EXIT_CODE_H

static inline int get_unix_exit_code( int status )
{
#ifdef WINE_IOS
    /* madeira-bcd (round 630, agent G3 S19; the Resident Evil Requiem demo RVW5FD and four older Dock logs): the app reads a pseudo-process's
     * end whole (the table of ended processes, DockGameEndRules, the exit report). Wine's stub status 0x80000100 ("unimplemented function
     * ... aborting") has a zero low byte and became 1 below, a plain code, so nothing downstream saw an error. On iOS nothing truncates the
     * value (wine_ios_exit keeps the int). */
    if ((unsigned int)status >= 0x80000000u) return status;
#endif
    /* prevent a nonzero exit code to end up truncated to zero in unix */
    if (status && !(status & 0xff)) return 1;
    return status;
}

#endif
