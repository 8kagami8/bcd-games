// SPDX-License-Identifier: GPL-3.0-only
// Copyright 2026 thebcd69 (BCD)
// BCD Material: additional terms under GPL-3.0 section 7 apply; see LICENSE-BCD.md.
//
// The heal of an ARM64EC import stub (ios_aux_iat_heal.h) and the lookup of a process's copy (ios_jit_translate.h), over a small
// kernel32 that calls one function of a small ntdll. One model per process: its tests run one at a time.

#ifndef AUX_IAT_HOST_H
#define AUX_IAT_HOST_H

#include <stddef.h>
#include <stdint.h>

/* The offsets in the two images (AUX_IAT_IMAGE bytes each). kernel32: a BL to the import stub, the stub, its continuation, the main IAT
 * slot and the AuxiliaryIAT slot. ntdll: the export's x64 fast-forward thunk and the function it goes to. */
enum
{
    AUX_IAT_IMAGE = 0x8000, AUX_IAT_TEXT = 0x4000, AUX_IAT_TEXT_SIZE = 0x1000,
    AUX_IAT_CALL = 0x4010, AUX_IAT_STUB = 0x4100, AUX_IAT_CONTINUATION = AUX_IAT_STUB + 12, AUX_IAT_MAIN_SLOT = 0x6000, AUX_IAT_AUX_SLOT = 0x7000,
    AUX_IAT_THUNK = 0x4200, AUX_IAT_FUNCTION = 0x4800
};

/* The images as mapped, one after the other: kernel32, ntdll, another image with kernel32's bytes, and one that is not readable. */
enum { AUX_IAT_PE_KERNEL32, AUX_IAT_PE_NTDLL, AUX_IAT_PE_OTHER, AUX_IAT_PE_GONE, AUX_IAT_PE_COUNT };
/* The copies in the JIT pool: kernel32, the shared ntdll, a child process's ntdll. */
enum { AUX_IAT_COPY_KERNEL32, AUX_IAT_COPY_NTDLL, AUX_IAT_COPY_CHILD_NTDLL, AUX_IAT_COPY_COUNT };

/* One entry of the mapping table. `owner`, `mapper`: PEBs, 0 for none. */
typedef struct { uintptr_t pe, copy, owner, mapper; } aux_iat_mapping;

/* Fresh images and copies, the slots as the loader leaves them, MADEIRA_IMAGE_RELOAD's default; 0 when there is no memory for them. */
int aux_iat_reset(void);
uintptr_t aux_iat_pe( int image );
uintptr_t aux_iat_copy( int copy );
void aux_iat_set_mappings( const aux_iat_mapping *mappings, int count );
void aux_iat_set_reload_mode( int mode );
void aux_iat_set_iat_directory( uint32_t rva );

/* A word of the pool, by its address in the view the code runs from, which is read-only. */
uint64_t aux_iat_read( uintptr_t address );
void aux_iat_write( uintptr_t address, uint64_t value );

uintptr_t aux_iat_translate( uintptr_t address, uintptr_t peb );
int aux_iat_heal( uintptr_t fault_pc, uintptr_t lr, uintptr_t peb, uintptr_t copy_pc );

#endif
