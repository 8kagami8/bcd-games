#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""reg-system32-view: system32's i386 reg.exe shows the 64-bit registry, syswow64's keeps the 32-bit one.

Runs the shipped reg.exe in both folders under the Wine of tests/host/wine."""
from pathlib import Path
import sys

import host_wine

KEY = r"HKLM\Software\BcdRegView"
REG64, REG32 = r"C:\windows\system32\reg.exe", r"C:\windows\syswow64\reg.exe"
QUERY = f"query {KEY} /v view"
# (what, command, the value it shows, or "" for none)
CASES = [
    ("system32: the 64-bit view", f"{REG64} {QUERY}", "is64"),
    ("system32 with /reg:32", f"{REG64} {QUERY} /reg:32", "is32"),
    ("system32 with /reg:64", f"{REG64} {QUERY} /reg:64", "is64"),
    ("syswow64: the 32-bit view", f"{REG32} {QUERY}", "is32"),
    ("syswow64 with /reg:64", f"{REG32} {QUERY} /reg:64", "is64"),
    ("system32 from a 32-bit program", rf"C:\windows\syswow64\cmd.exe /c {REG64} {QUERY}", "is32"),
    ("what system32 adds, in the 64-bit view", f"{REG32} query {KEY} /v added /reg:64", "new64"),
    ("what system32 adds, in the 32-bit view", f"{REG32} query {KEY} /v added /reg:32", ""),
    ("system32, MADEIRA_REG_SYSTEM32_VIEW=0", f"{REG64} {QUERY}", "is32"),
]

lines = ["@echo off", r"reg add HKCU\Software\Wine\DllOverrides /v reg.exe /d native /f >nul",
         rf"copy /y reg.exe {REG64} >nul", rf"copy /y reg.exe {REG32} >nul",
         f"{REG32} add {KEY} /v view /d is64 /f /reg:64 >nul", f"{REG32} add {KEY} /v view /d is32 /f /reg:32 >nul",
         f"{REG64} add {KEY} /v added /d new64 /f >nul"]
for i, (_, command, _) in enumerate(CASES):
    if i == len(CASES) - 1:
        lines.append("set MADEIRA_REG_SYSTEM32_VIEW=0")
    lines += [f"echo case {i}", f"{command} 2>nul"]

with host_wine.workdir("check-reg-view-") as t:
    exe = (host_wine.ROOT / "app/Madeira/i386-windows/reg.exe").read_bytes()
    # without its mark, and with the override above, Wine runs this file and not its own reg.exe
    (Path(t) / "reg.exe").write_bytes(exe.replace(b"Wine builtin DLL", bytes(16)))
    (Path(t) / "t.cmd").write_text("\r\n".join(lines) + "\r\n")
    rc, out, err = host_wine.run(t, "cmd", "/c", "t.cmd")

bad = 0
parts = out.split("case ")[1:]
if len(parts) != len(CASES):
    sys.exit(f"FAIL: the script did not run to its end (rc {rc})\n{out[-1500:]}\n{err[-1500:]}")
for (what, _, want), part in zip(CASES, parts):
    got = next((line.split()[-1] for line in part.splitlines() if "REG_SZ" in line), "")
    bad += got != want
    print(("ok   " if got == want else "FAIL ") + f"{what}: {got or 'nothing'}")
sys.exit(bool(bad))
