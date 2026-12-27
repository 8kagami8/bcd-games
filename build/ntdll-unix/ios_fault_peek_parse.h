/* The parser of env.MADEIRA_FAULT_PEEK, a comma list of <RVA-hex>:<length> (length 1 to 256): the number of items read, at most `max`.
 * Used by ios_fault_peek (signal_arm64_ios.c); tested by tests/swift (MadeiraFaultDiagTests). */
#ifndef IOS_FAULT_PEEK_PARSE_H
#define IOS_FAULT_PEEK_PARSE_H

static int ios_fault_peek_parse( const char *spec, uint64_t *rva, unsigned *len, int max )
{
    int n = 0;

    while (spec && *spec && n < max)
    {
        char *end;
        unsigned long long r = strtoull( spec, &end, 16 );
        unsigned long l;

        if (end == spec || *end != ':') break;
        spec = end + 1;
        l = strtoul( spec, &end, 10 );
        if (end == spec || l < 1 || l > 256) break;
        rva[n] = r; len[n] = (unsigned)l; n++;
        spec = end;
        if (*spec == ',') spec++;
        else break;
    }
    return n;
}

#endif
