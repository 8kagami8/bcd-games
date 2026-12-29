#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""d3d9-native-monitor: with d3d9 = native, GetAdapterMonitor answers with a monitor GetMonitorInfo knows (Spelunky: "Error getting monitor info").

Builds the 32-bit shim (dxmt/src/d3d9shim) with a stand-in for its native side, which answers with a placeholder that is no monitor, and runs it under the Wine of
tests/host/wine."""
from pathlib import Path
import os, subprocess, sys

import host_wine

MINGW = Path(os.environ.get("MINGW") or host_wine.ROOT / "toolchains/llvm-mingw-20260421-ucrt-macos-universal/bin")
SHIM = host_wine.ROOT / "dxmt/src/d3d9shim"
PROBE = r"""
#define CINTERFACE
#define COBJMACROS
#include <stdio.h>
#include "d3d9shim_object.h"

static LONG WINAPI native(UINT64 handle, unsigned int op, void *block)
{
    if (op == D3D9OP_init) ((struct d3d9_init_params *)block)->status = D3D9SHIM_INIT_OK;
    else if (op == D3D9SHIM_OP_create_interface) ((struct d3d9_create_interface_params *)block)->iface = 0x1000;
    else if (op == D3D9OP_D3D9Ex_GetAdapterMonitor)
    {
        struct d3d9_D3D9Ex_GetAdapterMonitor_params *p = block;
        p->ret = p->self == 0x1000 && p->adapter_idx == 0 ? 0x7777 : 0;
    }
    return 0;
}
UINT64 __wine_unixlib_handle;
LONG (WINAPI *__wine_unix_call_dispatcher)(UINT64, unsigned int, void *) = native;
LONG WINAPI __wine_init_unix_call(void) { return 0; }

int main(void)
{
    MONITORINFO info = {sizeof(info)};
    IDirect3D9 *d3d = Direct3DCreate9(D3D_SDK_VERSION);
    HMONITOR monitor = d3d ? IDirect3D9_GetAdapterMonitor(d3d, 0) : NULL;
    printf("%s, adapter 1: %p\n", GetMonitorInfoA(monitor, &info) ? "known" : "refused", d3d ? IDirect3D9_GetAdapterMonitor(d3d, 1) : NULL);
    return 0;
}
"""
CASES = [("the monitor of adapter 0", "known, adapter 1: 00000000"), ("MADEIRA_D3D9_NATIVE_MONITOR=0", "refused, adapter 1: 00000000")]

with host_wine.workdir("check-d3d9-monitor-") as t:
    T = Path(t)
    (T / "probe.c").write_text(PROBE)
    subprocess.run([str(MINGW / "i686-w64-mingw32-clang"), "-O1", "-w", f"-I{SHIM}", "-o", str(T / "probe.exe"), str(T / "probe.c"),
                    *map(str, sorted(SHIM.glob("*.c"))), "-luser32", "-lgdi32"], check=True)
    (T / "t.cmd").write_text("\r\n".join(["@echo off", "set MADEIRA_D3D9=native", "probe.exe", "set MADEIRA_D3D9_NATIVE_MONITOR=0", "probe.exe"]) + "\r\n")
    rc, out, err = host_wine.run(t, "cmd", "/c", "t.cmd")
got = out.splitlines()
bad = 0
for (what, want), line in zip(CASES, got + [""] * 2):
    bad += line != want
    print(("ok   " if line == want else "FAIL ") + f"{what}: {line}")
if bad:
    print(f"rc {rc}\n{err[-1500:]}")
sys.exit(bool(bad))
