// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.

// The mapping table, the JIT pool and the images around the headers the app uses.

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/mman.h>
#include <mach/mach.h>
#include <mach/mach_vm.h>

#include "aux_iat_host.h"

/* what the headers use of virtual_ios.c */
struct ios_jit_mapping { void *pe_base, *jit_base; size_t size, text_offset, text_size; void *owner_peb, *map_peb; };
static struct ios_jit_mapping ios_jit_mappings[8];
static int ios_jit_mapping_count;
static void *ios_jit_rx_base_global, *ios_jit_rw_base_global;
static size_t ios_jit_pool_size_global;
static int ios_safe_read64( uint64_t addr, uint64_t *out )
{
    mach_vm_size_t got = 0;

    if (addr < 0x1000 || (addr & 7)) return -1;
    return mach_vm_read_overwrite( mach_task_self(), addr, 8, (mach_vm_address_t)(uintptr_t)out, &got ) == KERN_SUCCESS && got == 8 ? 0 : -1;
}
#include "../../../../build/ntdll-unix/ios_jit_translate.h"
#include "../../../../build/ntdll-unix/ios_aux_iat_heal.h"
static int reload_mode;
static int ios_image_reload_mode(void) { return reload_mode; }

#define POOL_SIZE (AUX_IAT_COPY_COUNT * AUX_IAT_IMAGE)
#define PE_HEADER 0x80
#define IAT_DIRECTORY (PE_HEADER + 24 + 112 + 8 * 12)
static uint8_t *images, *rx, *rw;

static void put32( uint8_t *image, uint32_t rva, uint32_t v ) { memcpy( image + rva, &v, 4 ); }

/* adrp reg, slot; ldr reg, [reg, #slot] */
static void put_load( uint8_t *image, uint32_t rva, uint32_t reg, uint32_t slot )
{
    uint32_t pages = (slot >> 12) - (rva >> 12);

    put32( image, rva, 0x90000000u | (pages & 3) << 29 | (pages >> 2 & 0x7ffff) << 5 | reg );
    put32( image, rva + 4, 0xf9400000u | (slot & 0xfff) / 8 << 10 | reg << 5 | reg );
}

static int map_memory(void)
{
    FILE *file = tmpfile();
    int ok = 0;

    if (!file) return 0;
    if (!ftruncate( fileno( file ), POOL_SIZE ))
    {
        rw = mmap( NULL, POOL_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, fileno( file ), 0 );
        rx = mmap( NULL, POOL_SIZE, PROT_READ, MAP_SHARED, fileno( file ), 0 );
        images = mmap( NULL, AUX_IAT_PE_COUNT * AUX_IAT_IMAGE, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0 );
        ok = rw != MAP_FAILED && rx != MAP_FAILED && images != MAP_FAILED &&
             !mprotect( images + AUX_IAT_PE_GONE * AUX_IAT_IMAGE, AUX_IAT_IMAGE, PROT_NONE );
    }
    fclose( file );
    if (!ok) return 0;
    ios_jit_rx_base_global = rx;
    ios_jit_rw_base_global = rw;
    ios_jit_pool_size_global = POOL_SIZE;
    return 1;
}

uintptr_t aux_iat_pe( int image ) { return (uintptr_t)images + image * AUX_IAT_IMAGE; }
uintptr_t aux_iat_copy( int copy ) { return (uintptr_t)rx + copy * AUX_IAT_IMAGE; }

uint64_t aux_iat_read( uintptr_t address ) { return *(volatile uint64_t *)address; }
void aux_iat_write( uintptr_t address, uint64_t value ) { memcpy( rw + (address - (uintptr_t)rx), &value, 8 ); }

int aux_iat_reset(void)
{
    static const uint8_t thunk[10] = { 0x48, 0x8b, 0xc4, 0x48, 0x89, 0x58, 0x20, 0x55, 0x5d, 0xe9 };   /* mov rax,rsp; mov [rax+20h],rbx; push rbp; pop rbp; jmp */
    uint8_t *kernel32, *ntdll;

    if (!ios_jit_rx_base_global && !map_memory()) return 0;
    kernel32 = images + AUX_IAT_PE_KERNEL32 * AUX_IAT_IMAGE;
    ntdll = images + AUX_IAT_PE_NTDLL * AUX_IAT_IMAGE;
    memset( images, 0, AUX_IAT_PE_GONE * AUX_IAT_IMAGE );

    put32( kernel32, 0x3c, PE_HEADER );
    put32( kernel32, PE_HEADER, 0x4550 );
    put32( kernel32, PE_HEADER + 24, 0x20b );
    put32( kernel32, IAT_DIRECTORY, AUX_IAT_MAIN_SLOT );
    put32( kernel32, IAT_DIRECTORY + 4, 0x100 );
    put32( kernel32, AUX_IAT_CALL, 0x94000000u | (AUX_IAT_STUB - AUX_IAT_CALL) / 4 );
    put_load( kernel32, AUX_IAT_STUB, 16, AUX_IAT_AUX_SLOT );
    put32( kernel32, AUX_IAT_STUB + 8, 0xd61f0200 );   /* br x16 */
    put_load( kernel32, AUX_IAT_CONTINUATION, 11, AUX_IAT_MAIN_SLOT );
    memcpy( images + AUX_IAT_PE_OTHER * AUX_IAT_IMAGE, kernel32, AUX_IAT_IMAGE );

    memcpy( ntdll + AUX_IAT_THUNK, thunk, sizeof(thunk) );
    put32( ntdll, AUX_IAT_THUNK + 10, AUX_IAT_FUNCTION - (AUX_IAT_THUNK + 14) );

    memcpy( rw + AUX_IAT_COPY_KERNEL32 * AUX_IAT_IMAGE, kernel32, AUX_IAT_IMAGE );
    memcpy( rw + AUX_IAT_COPY_NTDLL * AUX_IAT_IMAGE, ntdll, AUX_IAT_IMAGE );
    memcpy( rw + AUX_IAT_COPY_CHILD_NTDLL * AUX_IAT_IMAGE, ntdll, AUX_IAT_IMAGE );
    aux_iat_write( aux_iat_copy( AUX_IAT_COPY_KERNEL32 ) + AUX_IAT_AUX_SLOT, aux_iat_copy( AUX_IAT_COPY_KERNEL32 ) + AUX_IAT_CONTINUATION );
    aux_iat_write( aux_iat_copy( AUX_IAT_COPY_KERNEL32 ) + AUX_IAT_MAIN_SLOT, aux_iat_pe( AUX_IAT_PE_NTDLL ) + AUX_IAT_THUNK );
    ios_jit_mapping_count = 0;
    reload_mode = 1;
    return 1;
}

void aux_iat_set_mappings( const aux_iat_mapping *mappings, int count )
{
    int i;

    if (count > (int)(sizeof(ios_jit_mappings) / sizeof(ios_jit_mappings[0]))) abort();
    for (i = 0; i < count; i++)
        ios_jit_mappings[i] = (struct ios_jit_mapping){ .pe_base = (void *)mappings[i].pe, .jit_base = (void *)mappings[i].copy, .size = AUX_IAT_IMAGE,
                                                        .text_offset = AUX_IAT_TEXT, .text_size = AUX_IAT_TEXT_SIZE,
                                                        .owner_peb = (void *)mappings[i].owner, .map_peb = (void *)mappings[i].mapper };
    ios_jit_mapping_count = count;
}

void aux_iat_set_reload_mode( int mode ) { reload_mode = mode; }
void aux_iat_set_iat_directory( uint32_t rva ) { put32( images + AUX_IAT_PE_KERNEL32 * AUX_IAT_IMAGE, IAT_DIRECTORY, rva ); }

uintptr_t aux_iat_translate( uintptr_t address, uintptr_t peb )
{
    return (uintptr_t)ios_jit_translate_addr_for_owner( (void *)address, (void *)peb );
}

int aux_iat_heal( uintptr_t fault_pc, uintptr_t lr, uintptr_t peb, uintptr_t copy_pc )
{
    return ios_jit_heal_aux_iat( fault_pc, lr, (void *)peb, copy_pc );
}
