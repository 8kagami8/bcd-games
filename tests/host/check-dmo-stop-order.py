#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""dmo-stop-order: a movie's decoder stops while the next filter keeps its only output buffer (Sabbat of the Witch hung when its movie was skipped).

Runs Wine's own test of the DMO wrapper (wine/dlls/qasf/tests/dmowrapper.c) on the shipped qasf.dll under the Wine of tests/host/wine."""
from pathlib import Path
import os, re, subprocess, sys

import host_wine

MINGW = Path(os.environ.get("MINGW") or host_wine.ROOT / "toolchains/llvm-mingw-20260421-ucrt-macos-universal/bin")
WINE = host_wine.ROOT / "wine"
DLL = host_wine.ROOT / "app/Madeira/i386-windows/qasf.dll"
# what qasf.dll is linked with too (mk/steps/5600-wine-pe.sh)
LIBS = [WINE / f"build-i386/{d}/i386-windows/lib{d.split('/')[1]}.a" for d in ("libs/strmbase", "libs/strmiids", "libs/dmoguids", "libs/uuid")]
# what those libraries need outside a Wine build: its debug channels, two names of its C runtime
DEBUG = r"""
#include <stdarg.h>
#include <stdio.h>
int _fltused;
int (__cdecl *_imp___vsnprintf)(char *, size_t, const char *, va_list) = vsnprintf;
unsigned char __cdecl __wine_dbg_get_channel_flags(void *channel) { return 0; }
const char *__cdecl __wine_dbg_strdup(const char *s) { return s; }
int __cdecl __wine_dbg_output(const char *s) { return 0; }
int __cdecl __wine_dbg_header(int cls, void *channel, const char *function) { return -1; }
int __cdecl __wine_dbg_vprintf(const char *format, va_list args) { return 0; }
"""

with host_wine.workdir("check-dmo-stop-") as t:
    T = Path(t)
    (T / "debug.c").write_text(DEBUG)
    (T / "include").mkdir()
    (T / "include/wine").symlink_to(WINE / "include/wine")
    subprocess.run([str(MINGW / "i686-w64-mingw32-clang"), "-O1", "-w", "-DSTANDALONE", "-DDECLSPEC_EXPORT=", "-include", "stddef.h", f"-I{T}/include", "-o", str(T / "dmowrapper.exe"),
                    str(WINE / "dlls/qasf/tests/dmowrapper.c"), str(T / "debug.c"), *map(str, LIBS),
                    "-lmsdmo", "-lole32", "-loleaut32", "-luser32", "-lgdi32"], check=True)
    (T / "include/wine").unlink()
    # without its mark, and with the override below, Wine loads this file and not its own qasf.dll
    (T / "qasf.dll").write_bytes(DLL.read_bytes().replace(b"Wine builtin DLL", bytes(16)))
    (T / "t.cmd").write_text("\r\n".join([
        "@echo off", r"reg add HKCU\Software\Wine\DllOverrides /v qasf /d native /f >nul", r"copy /y qasf.dll C:\windows\syswow64\qasf.dll >nul",
        "dmowrapper.exe dmowrapper", "set MADEIRA_DMO_STOP_ORDER=0", "dmowrapper.exe dmowrapper"]) + "\r\n")
    rc, out, err = host_wine.run(t, "cmd", "/c", "t.cmd")

runs = [int(n) for n in re.findall(r"(\d+) failures\)", out)]
if len(runs) != 2:
    sys.exit(f"FAIL: the test did not run to its end (rc {rc})\n{out[-1500:]}\n{err[-1500:]}")
bad = 0
for ok, what, failures in ((runs[0] == 0, "Wine's test of the DMO wrapper", runs[0]), (runs[1] > 0, "with MADEIRA_DMO_STOP_ORDER=0 the stop waits", runs[1])):
    bad += not ok
    print(("ok   " if ok else "FAIL ") + f"{what}: {failures} failures")
if bad:
    print("\n".join(line for line in out.splitlines() if "Test failed" in line))
sys.exit(bool(bad))
