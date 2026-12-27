/* The fault-safe reader of the 32-bit [term-stack] report and the code rows of [term-code]. Used by process_ios.c; tested by tests/swift
 * (MadeiraFaultDiagTests). */
#ifndef IOS_TERM_CODE_DIAG_H
#define IOS_TERM_CODE_DIAG_H

static int ios_t32_read( uint64_t addr, void *buf, size_t len )
{
    mach_vm_size_t got = 0;

    return addr >= 0x10000 && addr < 0x800000000000ULL &&
           mach_vm_read_overwrite( mach_task_self(), (mach_vm_address_t)addr, len, (mach_vm_address_t)buf, &got ) == KERN_SUCCESS &&
           got == len;
}

/* Night round 2026-11-11 (agents G8 S4 and D S16; Resident Evil 5 FG7VCN, NMC748, FT2NRC: the game's protected layer ends the process itself, exit code 0x5732d0f or
 * 91-92 million, from re5dx9.exe+0x16ca584 / a 32-bit anonymous page, no fault, so the fault dump never runs): the guest CODE at the exit. Rows of 32 bytes, "[term-code]",
 * through the fault-safe reader; unreadable bytes are printed as "??". */
static void ios_t32_code_rows( uint64_t win, const char *what, uint32_t at, unsigned before, unsigned after )
{
    unsigned off, len = before + after, k;
    uint32_t from = at - before;

    if (at < before) return;
    for (off = 0; off < len; off += 32)
    {
        uint8_t b[32];
        char hex[32 * 3 + 1];
        unsigned n = len - off < 32 ? len - off : 32;

        if (!ios_t32_read( win + from + off, b, n )) { snprintf( hex, sizeof(hex), "??" ); }
        else for (k = 0; k < n; k++) snprintf( hex + k * 3, 4, "%02x ", b[k] );
        dprintf( 2, "[term-code] %s %+d: %s\n", what, (int)off - (int)before, hex );
    }
}

#endif
