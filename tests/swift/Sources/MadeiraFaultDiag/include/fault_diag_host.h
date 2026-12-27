// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

#ifndef FAULT_DIAG_HOST_H
#define FAULT_DIAG_HOST_H

#include <stddef.h>
#include <stdint.h>

/* Where the 32-bit process's window lies. arm64 macOS reserves 0x1000000000-0x7000000000 in every process. */
#if defined(__aarch64__)
#define FAULT_DIAG_WINDOW 0x12000000000ULL
#else
#define FAULT_DIAG_WINDOW 0x2000000000ULL
#endif

int fault_diag_peek_parse( const char *spec, uint64_t *rva, unsigned *len, int max );

/* Each of these prints its report to stderr. `wow`: the thread belongs to a 32-bit process; `key`: MADEIRA_X86_FAULT_DUMP is set. */
void fault_diag_spin( int times, int wow, int key );
void fault_diag_page(void);
void fault_diag_x64( int wow, int key, int readable_page );
/* `code`: the RW and RX views hold code while the guest view is zero; else all three are zero. */
void fault_diag_alias( int code );
void fault_diag_rows(void);

/* Slot k of the ring holds the thread 0xe0 + 4 * k, its TEB at 0x70000000 + k * 0x100000. */
void fault_diag_ring_fill( unsigned frees, uint64_t freed_ms );
int fault_diag_ring_find( uint64_t addr, uint64_t now_ms, char *out, size_t size );

#endif
