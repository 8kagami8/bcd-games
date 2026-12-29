#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""nvapi-stay: after "no NVIDIA card" nvapi64.dll stays loaded, so a program that frees it and calls it again does not jump into unloaded code.

Runs the shipped nvapi64.dll under the Wine of tests/host/wine, with stand-ins for the two DLLs of DXMT it imports."""
from pathlib import Path
import os, re, shutil, subprocess, sys

import host_wine

MINGW = Path(os.environ.get("MINGW") or host_wine.ROOT / "toolchains/llvm-mingw-20260421-ucrt-macos-universal/bin")
DLL = host_wine.ROOT / "app/Madeira/arm64ec-windows/nvapi64.dll"
PROBE = r"""
#include <windows.h>
#include <stdio.h>
int main(void)
{
    HMODULE dll = LoadLibraryA("nvapi64.dll");
    void *(*query)(unsigned) = dll ? (void *)GetProcAddress(dll, "nvapi_QueryInterface") : NULL;
    int (*init)(void) = query ? query(0x0150e828) : NULL;
    int first;
    if (!init) { printf("not loaded %lu\n", GetLastError()); return 1; }
    first = init();
    FreeLibrary(dll);
    if (!GetModuleHandleA("nvapi64.dll")) printf("%d gone\n", first);
    else printf("%d stays %d\n", first, init());
    return 0;
}
"""


def build(*args):
    subprocess.run([str(MINGW / "x86_64-w64-mingw32-clang"), "-O1", "-w", *map(str, args)], check=True)


bad = 0
with host_wine.workdir("check-nvapi-stay-") as t:
    T = Path(t)
    shutil.copy(DLL, T / "nvapi64.dll")
    imports = subprocess.run([str(MINGW / "llvm-readobj"), "--coff-imports", str(DLL)], capture_output=True, text=True, check=True).stdout
    names = {"winemetal": set(), "dxgi": set()}
    for block in imports.split("Import {")[1:]:
        name = re.search(r"Name: (\w+)\.dll", block)
        if name and name[1].lower() in names:
            names[name[1].lower()] |= set(re.findall(r"Symbol: (\w+)", block))
    for name, symbols in names.items():
        (T / f"{name}.c").write_text("#include <stdlib.h>\n" + "".join(
            f'__declspec(dllexport) int {s}(void) {{ return {"getenv(" + chr(34) + "CARD" + chr(34) + ") ? 0 : 0x80004002" if s == "DXGIGetDebugInterface1" else 0}; }}\n'
            for s in sorted(symbols)))
        build("-shared", "-o", T / f"{name}.dll", T / f"{name}.c")
    (T / "probe.c").write_text(PROBE)
    build("-o", T / "probe.exe", T / "probe.c")
    (T / "t.cmd").write_text("\r\n".join(["@echo off", "probe.exe", "set MADEIRA_NVAPI_STAY=0", "probe.exe", "set MADEIRA_NVAPI_STAY=", "set CARD=1", "probe.exe"]) + "\r\n")
    rc, out, err = host_wine.run(t, "cmd", "/c", "t.cmd")
got = out.splitlines()
for what, want, line in zip(("no NVIDIA card", "no NVIDIA card, MADEIRA_NVAPI_STAY=0", "an NVIDIA card"), ("-6 stays -6", "-6 gone", "0 gone"), got + [""] * 3):
    bad += line != want
    print(("ok   " if line == want else "FAIL ") + f"{what}: {line}")
if bad:
    print(f"rc {rc}\n{err[-1500:]}")
sys.exit(bool(bad))
