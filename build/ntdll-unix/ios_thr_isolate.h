/* The value of env.MADEIRA_THREAD_FAULT_ISOLATE, a comma list of DLL names, and whether a module is one of them.
 * Used by thread_ios.c; tested by tests/swift (MadeiraNtdllTests). */
#ifndef IOS_THR_ISOLATE_H
#define IOS_THR_ISOLATE_H

#define IOS_THR_ISOLATE_MAX 4

/* The names of a key value, or 0: 1-4 names separated by ',', each 1-64 characters of [A-Za-z0-9._-] ending ".dll" (any case);
 * anything else turns the key off as a whole. */
static int ios_thr_isolate_parse( const char *value, char out[][65], int max )
{
    int n = 0;
    const char *p = value;

    if (!value || !*value) return 0;
    for (;;)
    {
        const char *end = p;
        size_t len;
        while (*end && *end != ',') end++;
        len = (size_t)(end - p);
        if (!len || len > 64 || n >= max) return 0;
        for (size_t i = 0; i < len; i++)
        {
            char c = p[i];
            if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-')) return 0;
            out[n][i] = (c >= 'A' && c <= 'Z') ? (char)(c - 'A' + 'a') : c;
        }
        out[n][len] = 0;
        if (len < 5 || strcmp( out[n] + len - 4, ".dll" )) return 0;
        n++;
        if (!*end) break;
        p = end + 1;
    }
    return n;
}

/* Whether a module's file name is one of the listed DLLs (case-insensitive). */
static int ios_thr_isolate_match( const char *name, char list[][65], int n )
{
    char low[65];
    size_t len, i;

    if (!name) return 0;
    len = strlen( name );
    if (!len || len > 64) return 0;
    for (i = 0; i <= len; i++) low[i] = (name[i] >= 'A' && name[i] <= 'Z') ? (char)(name[i] - 'A' + 'a') : name[i];
    for (i = 0; i < (size_t)n; i++) if (!strcmp( low, list[i] )) return 1;
    return 0;
}

#endif
