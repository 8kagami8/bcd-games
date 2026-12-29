// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
//
// The log-only fault reports of build/ntdll-unix, built for the Mac: stand-ins for the engine around the real headers, and the
// guest memory each test reports on. The reports go to stderr; most print a limited number of times per process.

#pragma clang diagnostic ignored "-Wunused-function"

#include <pthread.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/mman.h>
#include <mach/mach.h>
#include <mach/mach_error.h>
#include <mach/mach_vm.h>

#include "fault_diag_host.h"

/* An arm64 Mac's SDK has arm_thread_state64_t and the accessor macro; an Intel Mac's has neither. */
#if !defined(__aarch64__)
typedef struct { uint64_t __x[29]; uint64_t __fp, __lr, __sp, __pc; uint32_t __cpsr; } arm_thread_state64_t;
#define __darwin_arm_thread_state64_get_pc(s) ((s).__pc)
#endif
void *ios_jit_rx_base_global; size_t ios_jit_pool_size_global;
static int ios_jit_low_contains( uintptr_t a ) { (void)a; return 0; }
static uint64_t g_mod_base, g_mod_size;                       /* the one "registered 64-bit module" */
static const char *ios_pe_module_name( uint64_t base ) { (void)base; return "game.exe"; }
unsigned long long ios_jit_module_base_for_va( unsigned long long va, unsigned long long *size_out )
{ if (g_mod_base && va >= g_mod_base && va < g_mod_base + g_mod_size) { *size_out = g_mod_size; return g_mod_base; } return 0; }
static uint64_t g_exact_rip;
uint64_t ios_native_rip_from_hostpc( uint64_t a, uint64_t b, const char **why ) { (void)a; (void)b; *why = "stub"; return g_exact_rip; }
int ios_dump_fault_region_report( void *addr ) { (void)addr; return 1; }
void ios_x86f_alloc_ring_dump( uint32_t fault ) { (void)fault; }
#define IOS_WN32_TEB_WOWOFF 0x180c
#include "../../../../build/ntdll-unix/ios_av_args_diag.h"
#include "../../../../build/ntdll-unix/ios_wow_null_diag.h"
#include "../../../../build/ntdll-unix/ios_int3_x86_diag.h"
#include "../../../../build/ntdll-unix/ios_x86_fault_diag.h"
#include "../../../../build/ntdll-unix/ios_fault_peek_parse.h"
static int ios_ajan2_read( uint64_t addr, void *buf, size_t len ) { return ios_av_args_read( addr, buf, len ); }
static uintptr_t g_alias_rw, g_alias_rx;
uintptr_t ios_jit_anon_alias_lookup( uintptr_t a ) { (void)a; return g_alias_rw; }
uintptr_t ios_jit_anon_alias_lookup_rx( uintptr_t a ) { (void)a; return g_alias_rx; }
#include "../../../../build/ntdll-unix/ios_noexec_alias_diag.h"
#include "../../../../build/ntdll-unix/ios_term_code_diag.h"
#include "../../../../build/ntdll-unix/ios_teb_free_ring.h"
typedef struct { struct { void *StackBase; } Tib; void *DeallocationStack; uint8_t rest[0x2000]; } TEB;   /* the two fields the report reads */
#include "../../../../build/ntdll-unix/ios_stack_narrow_diag.h"

static void put32( uint8_t *W, uint32_t g, uint32_t v ) { memcpy( W + g, &v, 4 ); }
static void put16( uint8_t *W, uint32_t g, uint16_t v ) { memcpy( W + g, &v, 2 ); }
static void put_ascii( uint8_t *W, uint32_t g, const char *s ) { memcpy( W + g, s, strlen( s ) + 1 ); }
static void put_wide( uint8_t *W, uint32_t g, const char *s ) { size_t i; for (i = 0; s[i]; i++) put16( W, g + 2 * (uint32_t)i, (unsigned char)s[i] ); }

/* a 32-bit process in the window: TEB64 at 0x10000 (WowTebOffset 0x2000), TEB32 at 0x12000, PEB32 at 0x20000, three modules */
static void build_process( uint8_t *W )
{
    uint32_t ldr = 0x21000, head = ldr + 0x0c;
    struct { uint32_t base, size; const char *name; uint32_t e; } mods[3] = { { 0x400000, 0x400000, "game.exe", 0x22000 }, { 0x1000000, 0x100000, "winmm.asi", 0x22100 },
                                                                            { 0x2000000, 0x100000, "kernel32.dll", 0x22200 } };
    int i;

    put32( W, 0x10000 + 0x180c, 0x2000 );
    put32( W, 0x12000 + 0x18, 0x12000 ); put32( W, 0x12000 + 0x30, 0x20000 );
    put32( W, 0x20000 + 0x0c, ldr );
    put32( W, head, mods[0].e );
    for (i = 0; i < 3; i++)
    {
        put32( W, mods[i].e, i < 2 ? mods[i + 1].e : head );
        put32( W, mods[i].e + 0x18, mods[i].base ); put32( W, mods[i].e + 0x20, mods[i].size );
        put32( W, mods[i].e + 0x2c, (uint32_t)(strlen( mods[i].name ) * 2) ); put32( W, mods[i].e + 0x30, 0x23000 + i * 0x100 );
        put_wide( W, 0x23000 + i * 0x100, mods[i].name );
    }
    /* winmm.asi: a PE32 with one import descriptor (kernel32.dll: Sleep, GetTickCount); its IAT is at RVA 0x2300 */
    {
        uint32_t b = 0x1000000, nt = b + 0x80;
        put16( W, b, 0x5a4d ); put32( W, b + 0x3c, 0x80 ); put32( W, nt, 0x4550 ); put16( W, nt + 0x18, 0x10b );
        put32( W, nt + 0x80, 0x2000 ); put32( W, nt + 0x84, 0x100 );                 /* import directory */
        put32( W, b + 0x2000 + 0, 0x2100 ); put32( W, b + 0x2000 + 12, 0x2200 ); put32( W, b + 0x2000 + 16, 0x2300 );   /* OFT, Name, FirstThunk */
        put32( W, b + 0x2100, 0x2400 ); put32( W, b + 0x2104, 0x2410 ); put32( W, b + 0x2108, 0 );
        put32( W, b + 0x2300, 0x1000500 ); put32( W, b + 0x2304, 0x2000100 );          /* the IAT: slot 0 -> the hook stub, slot 1 -> kernel32 */
        put_ascii( W, b + 0x2200, "kernel32.dll" ); put16( W, b + 0x2400, 0 ); put_ascii( W, b + 0x2402, "Sleep" );
        put16( W, b + 0x2410, 0 ); put_ascii( W, b + 0x2412, "GetTickCount" );
    }
    /* the spin: game.exe+0x1000 is jmp [winmm.asi IAT slot 0]; the hook stub at winmm.asi+0x500 is jmp [IAT slot 1]; kernel32+0x100 is ret 4 */
    { const uint8_t j0[6] = { 0xff, 0x25, 0x00, 0x23, 0x00, 0x01 }, j1[6] = { 0xff, 0x25, 0x04, 0x23, 0x00, 0x01 }, rt[3] = { 0xc2, 0x04, 0x00 };
      memcpy( W + 0x401000, j0, 6 ); memcpy( W + 0x1000500, j1, 6 ); memcpy( W + 0x2000100, rt, 3 ); }
}

/* The window of the 32-bit process, 4 GB-aligned (the spin report derives its base from the TEB's address), wherever there is room. */
static uint8_t *window(void)
{
    mach_vm_address_t w = 0;
    kern_return_t kr = mach_vm_map( mach_task_self(), &w, 0x4000000, 0xffffffffULL, VM_FLAGS_ANYWHERE, MEMORY_OBJECT_NULL, 0, FALSE,
                                    VM_PROT_READ | VM_PROT_WRITE, VM_PROT_ALL, VM_INHERIT_DEFAULT );

    if (kr != KERN_SUCCESS) { fprintf( stderr, "no memory for the window: %s\n", mach_error_string( kr ) ); abort(); }
    build_process( (uint8_t *)(uintptr_t)w );
    return (uint8_t *)(uintptr_t)w;
}

static void set_dump_key( int on )
{
    if (on) setenv( "MADEIRA_X86_FAULT_DUMP", "1", 1 ); else unsetenv( "MADEIRA_X86_FAULT_DUMP" );
}

int fault_diag_peek_parse( const char *spec, uint64_t *rva, unsigned *len, int max )
{
    return ios_fault_peek_parse( spec, rva, len, max );
}

void fault_diag_spin( int times, int wow, int key )
{
    uint8_t *W = window();

    set_dump_key( key );
    if (!wow) put32( W, 0x10000 + 0x180c, 0 );
    while (times--) ios_x86_spin_code( (uint64_t)(uintptr_t)W + 0x10000, 0x401000 );
}

void fault_diag_page(void)
{
    uint8_t *W = window();
    uint64_t win = (uint64_t)(uintptr_t)W;
    struct ios_x86f_reread rr[2];
    struct ios_wn32_mod mods[1] = { { 0x400000, 0x400000, "game.exe" } };
    memset( W + 0x300000, 0, 0x100 ); put32( W, 0x300004, 0x0db82238 );
    ios_x86f_page_state( win, "ESI", 0x300004 );
    ios_x86f_page_state( win, "the fault address", 0x3ff0000 );    /* 0x3ff0000 + win is inside the mapping: a page that exists */
    ios_x86f_page_state( win, "EDI", 0x4000000 + 0x100000 );       /* past the window's end: no region of ours (or another mapping) */
    put32( W, 0x300040, 0x11112222 );                              /* the allocation head, 64 KB below */
    ios_x86f_alloc_start( win, "ESI", 0x300004 );
    rr[0].name = "ESI"; rr[0].v = 0x300000; rr[0].fgot = ios_i3x_read( win + 0x300000, rr[0].first, rr[0].fvalid, IOS_X86F_OBJ_BYTES );
    rr[1].name = "EDI"; rr[1].v = 0x310000; rr[1].fgot = ios_i3x_read( win + 0x310000, rr[1].first, rr[1].fvalid, IOS_X86F_OBJ_BYTES );
    put32( W, 0x300004, 0 );                                       /* ESI+4 reads back as zero after the pause: the report says so */
    ios_x86f_reread_report( win, rr, 2, mods, 1 );
}

void fault_diag_x64( int wow, int key, int readable_page )
{
    arm_thread_state64_t st; memset( &st, 0, sizeof(st) );
    uint8_t *mod = mmap( NULL, 0x100000, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0 );
    uint8_t *heap = mmap( NULL, 0x10000, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0 );
    uint8_t *jit = mmap( NULL, 0x10000, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0 );
    uint8_t *teb = mmap( NULL, 0x4000, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0 );
    uint64_t frame[16] = { 0x123456, 0, 0, 0x1402714ca };
    g_mod_base = (uint64_t)(uintptr_t)mod; g_mod_size = 0x100000;
    /* a PE32+ header: Machine 0x8664, 2 sections, TimeDateStamp, SizeOfOptionalHeader 0xf0, SizeOfImage, CheckSum; sections .text and .data */
    put32( mod, 0x3c, 0x80 ); put32( mod, 0x80, 0x4550 ); put16( mod, 0x84, 0x8664 ); put16( mod, 0x86, 2 ); put32( mod, 0x88, 0x5f5e1000 ); put16( mod, 0x94, 0xf0 );
    put16( mod, 0x98, 0x20b ); put32( mod, 0x98 + 0x38, 0x100000 ); put32( mod, 0x98 + 0x40, 0xabcdef01 );
    memcpy( mod + 0x80 + 0x18 + 0xf0, ".text\0\0\0", 8 ); put32( mod, 0x80 + 0x18 + 0xf0 + 8, 0x80000 ); put32( mod, 0x80 + 0x18 + 0xf0 + 12, 0x1000 ); put32( mod, 0x80 + 0x18 + 0xf0 + 36, 0x60000020 );
    memcpy( mod + 0x80 + 0x18 + 0xf0 + 40, ".data\0\0\0", 8 ); put32( mod, 0x80 + 0x18 + 0xf0 + 40 + 8, 0x1000 ); put32( mod, 0x80 + 0x18 + 0xf0 + 40 + 12, 0x90000 ); put32( mod, 0x80 + 0x18 + 0xf0 + 40 + 36, 0xc0000040 );
    /* the object RBX points at: a vtable-like code pointer, a heap pointer to a second object, a NULL array pointer */
    { uint64_t obj[12] = { (uint64_t)(uintptr_t)mod + 0x1234, (uint64_t)(uintptr_t)heap + 0x2000, 0, 0xdead, 0, 0, 0x41, 0, 0, 0, 0, 0 }; memcpy( heap, obj, sizeof(obj) ); }
    { uint64_t second[4] = { 0x1111, 0x2222, 0x3333, 0x4444 }; memcpy( heap + 0x2000, second, sizeof(second) ); }
    ios_jit_rx_base_global = jit; ios_jit_pool_size_global = 0x10000;
    st.__pc = (uint64_t)(uintptr_t)jit + 0x100; st.__x[28] = (uint64_t)(uintptr_t)frame;
    g_exact_rip = (uint64_t)(uintptr_t)mod + 0x1000;
    st.__x[27] = (uint64_t)(uintptr_t)heap;                          /* RBX */
    st.__x[23] = (uint64_t)(uintptr_t)heap + 0x8000;                 /* RSP: readable, zeros */
    st.__x[8] = 0; st.__x[0] = (uint64_t)(uintptr_t)mod + 0x2000;    /* RAX = 0, RCX = a module address (code or data) */
    put32( teb, 0x180c, wow ? 0x2000 : 0 );
    set_dump_key( key );
    if (readable_page) { ios_x64_fault_av( &st, (uintptr_t)teb, (uint64_t)(uintptr_t)heap + 8 ); return; }   /* a protection fault, not a wild pointer */
    ios_x64_fault_av( &st, (uintptr_t)teb, 0x8 );
    ios_x64_fault_av( &st, (uintptr_t)teb, 0x8 );                    /* the redelivery of the same fault */
}

void fault_diag_alias( int code )
{
    /* three 16 KB-aligned pages (the line works on the 16 KB page of the RIP) */
    uint8_t *g = (uint8_t *)(((uintptr_t)mmap( NULL, 0x8000, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0 ) + 0x3fff) & ~(uintptr_t)0x3fff);
    uint8_t *rw = (uint8_t *)(((uintptr_t)mmap( NULL, 0x8000, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0 ) + 0x3fff) & ~(uintptr_t)0x3fff);
    uint8_t *rx = (uint8_t *)(((uintptr_t)mmap( NULL, 0x8000, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0 ) + 0x3fff) & ~(uintptr_t)0x3fff);
    if (code) { memset( rw, 0x90, 0x4000 ); memset( rx, 0x90, 0x4000 ); }   /* the guest view is zero while rw / rx hold code: BCD's aliasing */
    g_alias_rw = (uintptr_t)rw; g_alias_rx = (uintptr_t)rx;
    ios_noexec_alias_views( (uint64_t)(uintptr_t)g + 0x1230 );
}

void fault_diag_rows(void)
{
    uint8_t *m = mmap( NULL, 0x8000, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0 );
    size_t i;
    for (i = 0; i < 0x8000; i++) m[i] = (uint8_t)i;
    munmap( m + 0x4000, 0x4000 );                                   /* the upper half is gone */
    /* win = m: guest 0x100 .. : 64 bytes at 0x1000 (readable), 192 before + 32 after 0x3fe0 (the last 32 cross into the hole) */
    ios_t32_code_rows( (uint64_t)(uintptr_t)m, "at EIP", 0x1000, 0, 64 );
    ios_t32_code_rows( (uint64_t)(uintptr_t)m, "ret", 0x2000, 192, 32 );
    ios_t32_code_rows( (uint64_t)(uintptr_t)m, "ret", 0x3ff0, 32, 32 );
}

void fault_diag_ring_fill( unsigned frees, uint64_t freed_ms )
{
    unsigned k;

    ios_teb_free_n = frees;
    for (k = 0; k < 16; k++)
    {
        struct ios_teb_free_rec *r = &ios_teb_free_ring[k];

        r->teb = 0x70000000 + k * 0x100000; r->ks = r->teb + 0x10000; r->ks_end = r->ks + 0x4000; r->st_lo = r->teb + 0x40000; r->st_hi = r->teb + 0x80000;
        r->tid = 0xe0 + 4 * k; r->by_tid = 0xd0; r->ms = freed_ms;
    }
}

int fault_diag_ring_find( uint64_t addr, uint64_t now_ms, char *out, size_t size )
{
    return ios_teb_free_find( (uintptr_t)addr, now_ms, out, size );
}

uint64_t fault_diag_stack_real( uint64_t address, uint64_t length, uint64_t reservation, uint64_t base )
{
    return ios_stack_narrow_real( address, length, reservation, base );
}

void fault_diag_stack( int times, int access, int wow, uint64_t address, uint64_t reservation, uint64_t base )
{
    static TEB teb;
    int32_t offset = wow ? 0x2000 : 0;

    teb.DeallocationStack = (void *)(uintptr_t)reservation;
    teb.Tib.StackBase = (void *)(uintptr_t)base;
    memcpy( (uint8_t *)&teb + IOS_WN32_TEB_WOWOFF, &offset, sizeof(offset) );
    while (times--) ios_stack_narrow_diag( (uintptr_t)&teb, access ? EXC_BAD_ACCESS : EXC_BAD_INSTRUCTION, address );
}
