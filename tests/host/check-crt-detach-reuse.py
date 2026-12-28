#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""crt-detach-reuse: a C runtime call after DLL_THREAD_DETACH gets new thread data, not the freed block.

Compiles the whole of wine/dlls/msvcrt/main.c for this Mac and calls its DllMain, with stand-ins for the TLS slot and the heap."""
from pathlib import Path
import re, subprocess, sys, tempfile

R = Path(__file__).resolve().parents[2]
SRC = r"""
#include <stdarg.h>
#include "windef.h"
static char teb[0x2000];   /* winbase.h reads the last error from it, through x18 on Windows */
#define NtCurrentTeb() ((struct _TEB *)teb)
#include "main.c"
#include <stdio.h>
static void *slot, *freed;
static const char *off;
void * WINAPI TlsGetValue( DWORD i ) { return slot; }
BOOL WINAPI TlsSetValue( DWORD i, void *v ) { slot = v; return TRUE; }
BOOL WINAPI HeapFree( HANDLE h, DWORD f, void *p ) { if (p) freed = p; return TRUE; }
DWORD WINAPI GetEnvironmentVariableW( LPCWSTR n, LPWSTR b, DWORD c ) { if (!off) return 0; b[0] = off[0]; b[1] = 0; return 1; }
int main( int argc, char **argv )
{
    static thread_data_t data;
    static char peb[0x1000];
    *(void **)(teb + 0x60) = peb;   /* GetProcessHeap */
    off = argc > 1 ? argv[1] : NULL;
    msvcrt_init_detach_reuse();
    slot = &data;
    DllMain( NULL, DLL_THREAD_DETACH, NULL );
    printf( "%s", freed != &data ? "not freed" : slot ? "freed data in the slot" : "slot clear" );
    return 0;
}
"""
bad = 0
with tempfile.TemporaryDirectory() as t:
    T = Path(t)
    (T / "t.c").write_text(SRC)
    clang = ["xcrun", "-sdk", "macosx", "clang", "-arch", "arm64", "-w"]
    inc = [R / "wine/dlls/msvcrt", R / "wine/include/msvcrt", R / "wine/include", R / "wine/build-arm64ec/include"]
    subprocess.run([*clang, "-D__WINESRC__", "-D_MSVCR_VER=70", "-DWINE_NO_LONG_TYPES", "-fshort-wchar", "-fno-builtin", *[f"-I{i}" for i in inc],
                    "-c", "-o", t + "/t.o", t + "/t.c"], check=True)
    # the rest of the DLL: a function that returns 0 for each missing symbol
    miss = subprocess.run([*clang, "-o", t + "/t", t + "/t.o"], capture_output=True, text=True).stderr
    (T / "rest.c").write_text("".join(f"long {n}(void) {{ return 0; }}\n" for n in re.findall(r'^  "_(\w+)", referenced from', miss, re.M)))
    subprocess.run([*clang, "-fno-builtin", "-o", t + "/t", t + "/t.o", t + "/rest.c"], check=True)
    for args, want in (([], "slot clear"), (["0"], "freed data in the slot")):
        got = subprocess.run([t + "/t", *args], capture_output=True, text=True, timeout=20).stdout
        bad += got != want
        print(("ok   " if got == want else "FAIL ") + f"switch {args or 'unset'}: {got}")
sys.exit(bool(bad))
