/* The ring of the last 16 threads whose memory the raw hand-off released (thread_ios.c, [teb-uaf]) and its lookup. Tested by tests/swift
 * (MadeiraFaultDiagTests). */
#ifndef IOS_TEB_FREE_RING_H
#define IOS_TEB_FREE_RING_H

struct ios_teb_free_rec { uintptr_t ks, ks_end, st_lo, st_hi, teb; unsigned tid, by_tid; uint64_t ms; };
static struct ios_teb_free_rec ios_teb_free_ring[16];
static volatile unsigned ios_teb_free_n;

/* 1 and a text when addr lies in the TEB block, kernel stack or stack of a thread whose memory the raw hand-off released recently (newest first). */
static int ios_teb_free_find( uintptr_t addr, uint64_t now_ms, char *out, size_t outsz )
{
    unsigned n = ios_teb_free_n, i;

    for (i = 0; i < 16 && i < n; i++)
    {
        const struct ios_teb_free_rec *r = &ios_teb_free_ring[(n - 1 - i) & 15];
        const char *what = NULL;

        if (!r->teb) continue;
        if (r->ks && addr >= r->ks && addr < r->ks_end) what = "kernel stack (the pthread_t is at its top)";
        else if (r->st_lo && addr >= r->st_lo && addr < r->st_hi) what = "stack";
        else if (addr >= r->teb && addr < r->teb + 0x2000) what = "TEB block";
        if (!what) continue;
        snprintf( out, outsz, "%s of tid=%04x, freed %llu ms ago by the exit of tid=%04x (TEB %p, kernel stack %p..%p, stack %p..%p; entry %u of the last 16)", what, r->tid,
                  (unsigned long long)(now_ms - r->ms), r->by_tid, (void *)r->teb, (void *)r->ks, (void *)r->ks_end, (void *)r->st_lo, (void *)r->st_hi, i );
        return 1;
    }
    return 0;
}

#endif
