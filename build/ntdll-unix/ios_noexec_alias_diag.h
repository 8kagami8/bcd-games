/* Night round 2026-11-11 (agent G2 S10; Black Mesa 8V90T6: a 32-bit Source game's Qt 5 Quick menu calls from Qt5Qml.dll into a page of its QML JIT region that was never
 * executable and holds zeros): when the page of the RIP lies in a live anonymous JIT alias (the JIT pool's RW and RX views of guest memory), say what the three views
 * hold: the 16 KB at the guest address, at the RW view and at the RX view, as a count of non-zero bytes and an FNV-1a 64 hash each. "the guest view has zeros while rw has
 * code" is a BCD aliasing fault; "all three zero" means the program's JIT never wrote it (a bug of the compiler's own page bookkeeping: Qt's 16 KB allocation against
 * Wine's 4 KB protections). The page's logical protection and the number of protect toggles are in virtual_ios.c and are not read here. Log only, behind the caller's cap.
 * The includer defines ios_ajan2_read, the fault-safe reader. Tested by tests/swift (MadeiraFaultDiagTests). */
#ifndef IOS_NOEXEC_ALIAS_DIAG_H
#define IOS_NOEXEC_ALIAS_DIAG_H

static void ios_noexec_alias_views( uint64_t addr )
{
    extern uintptr_t ios_jit_anon_alias_lookup( uintptr_t fault_addr );
    extern uintptr_t ios_jit_anon_alias_lookup_rx( uintptr_t fault_addr );
    uint64_t pg = addr & ~0x3fffULL, rw, rx, view[3];
    unsigned long long hash[3] = { 0, 0, 0 }, nz[3] = { 0, 0, 0 };
    int ok[3] = { 0, 0, 0 }, v;

    if (!addr || !(rw = ios_jit_anon_alias_lookup( (uintptr_t)pg ))) return;
    rx = ios_jit_anon_alias_lookup_rx( (uintptr_t)pg );
    view[0] = pg; view[1] = rw; view[2] = rx;
    for (v = 0; v < 3; v++)
    {
        uint8_t buf[0x1000];
        unsigned off, i;
        unsigned long long h = 0xcbf29ce484222325ULL;

        if (!view[v]) continue;
        ok[v] = 1;
        for (off = 0; off < 0x4000; off += 0x1000)
        {
            if (!ios_ajan2_read( view[v] + off, buf, sizeof(buf) )) { ok[v] = 0; break; }
            for (i = 0; i < sizeof(buf); i++) { h = (h ^ buf[i]) * 0x100000001b3ULL; nz[v] += buf[i] != 0; }
        }
        hash[v] = h;
    }
    dprintf( STDERR_FILENO, "[noexec-who] alias: the RIP's 16 KB page is in a live anonymous JIT alias; guest view 0x%llx nonzero=%s%llu hash=%s%016llx | rw view 0x%llx nonzero=%s%llu hash=%s%016llx | "
             "rx view 0x%llx nonzero=%s%llu hash=%s%016llx; %s\n", (unsigned long long)view[0], ok[0] ? "" : "(unreadable) ", nz[0], ok[0] ? "" : "(unreadable) ", hash[0],
             (unsigned long long)view[1], ok[1] ? "" : "(unreadable) ", nz[1], ok[1] ? "" : "(unreadable) ", hash[1],
             (unsigned long long)view[2], ok[2] ? "" : "(unreadable) ", nz[2], ok[2] ? "" : "(unreadable) ", hash[2],
             !(ok[0] && ok[1]) ? "a view could not be read"
             : hash[0] == hash[1] && (!ok[2] || hash[1] == hash[2]) ? "the views agree (what is zero is zero in all of them: the program's JIT never wrote it)"
             : "the views DIFFER (an aliasing fault of BCD's, not the program's)" );
}

#endif
