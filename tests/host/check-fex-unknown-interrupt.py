#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""An INT number Windows has no handler for ends as an access violation, as on Windows, in both FEX modules.

Compiles the whole of Source/Windows/Common/Exception.h of bcd/xtajit64 and bcd/xtajit-wow64 for this Mac and gives its
HandleGuestException the faults the JIT raises for INT instructions."""
from pathlib import Path
import subprocess, sys, tempfile

R = Path(__file__).resolve().parents[2]
SRC = r"""
#include <FEXCore/Core/SignalDelegator.h>
#include <Source/Windows/Common/Exception.h>
#include <stdio.h>
void LogMan::Msg::MFmtImpl(LogMan::DebugLevels, const char *, const fmt::format_args &) {}
static int bad;
template<typename T> static EXCEPTION_RECORD raise(unsigned err_code)
{
  FEXCore::Core::CpuStateFrame::SynchronousFaultDataStruct fault {};
  fault.FaultToTopAndGeneratedException = true;
  fault.Signal = FEXCore::Core::FAULT_SIGSEGV;
  fault.TrapNo = FEXCore::X86State::X86_TRAPNO_GP;
  fault.err_code = err_code;
  T rip = 0x401000;
  BOOL first = TRUE;
  return FEX::Windows::HandleGuestException<T>(fault, EXCEPTION_RECORD {}, rip, T(1), T(2), first);
}
template<typename T> static void check(const char *what, unsigned err_code, DWORD code, DWORD params, ULONG_PTR p0 = 0, ULONG_PTR p1 = 0)
{
  const auto r = raise<T>(err_code);
  const bool ok = r.ExceptionCode == code && r.NumberParameters == params && r.ExceptionInformation[0] == p0 && r.ExceptionInformation[1] == p1;
  printf("%s %zu-bit, %s: %08x, %u parameters\n", ok ? "ok  " : "FAIL", sizeof(T) * 8, what, (unsigned)r.ExceptionCode, (unsigned)r.NumberParameters);
  bad |= !ok;
}
/* the JIT's error code for INT n */
static constexpr unsigned INT(unsigned n) { return n << 3 | 0b010; }
template<typename T> static void all()
{
  check<T>("int 0x20", INT(0x20), 0xc0000005, 2, 0, ~ULONG_PTR(0));
  check<T>("int 0x80", INT(0x80), 0xc0000005, 2, 0, ~ULONG_PTR(0));
  check<T>("int 0xff", INT(0xff), 0xc0000005, 2, 0, ~ULONG_PTR(0));
  check<T>("int 3", INT(3), 0x80000003, 1);
  check<T>("int 0x29", INT(0x29), 0xc0000409, 1, 2);
  check<T>("int 0x2c", INT(0x2c), 0xc0000420, 0);
  check<T>("int 0x2d", INT(0x2d), 0x80000003, 1, 1);
  check<T>("a privileged instruction", 0, 0xc0000096, 0);
}
int main()
{
  all<uint64_t>();
  all<uint32_t>();
  return bad;
}
"""
# the Windows names Exception.h and FEX's headers use
WIN = """#pragma once
#include <stdint.h>
typedef uint32_t DWORD; typedef int BOOL; typedef uintptr_t ULONG_PTR;
#define TRUE 1
#define FALSE 0
typedef struct _EXCEPTION_RECORD { DWORD ExceptionCode, ExceptionFlags; struct _EXCEPTION_RECORD *ExceptionRecord; void *ExceptionAddress;
  DWORD NumberParameters; ULONG_PTR ExceptionInformation[15]; } EXCEPTION_RECORD;
#define EXCEPTION_NONCONTINUABLE 1
#define EXCEPTION_EXECUTE_FAULT 8
#define EXCEPTION_BREAKPOINT 0x80000003u
#define EXCEPTION_SINGLE_STEP 0x80000004u
#define EXCEPTION_ACCESS_VIOLATION 0xc0000005u
#define EXCEPTION_ILLEGAL_INSTRUCTION 0xc000001du
#define EXCEPTION_INT_OVERFLOW 0xc0000095u
#define EXCEPTION_PRIV_INSTRUCTION 0xc0000096u
#define STATUS_STACK_BUFFER_OVERRUN 0xc0000409u
#define STATUS_ASSERTION_FAILURE 0xc0000420u
"""
bad = 0
with tempfile.TemporaryDirectory() as t:
    T = Path(t)
    (T / "t.cpp").write_text(SRC)
    (T / "win").mkdir()
    for h in ("ntstatus.h", "windef.h", "winternl.h"):
        (T / "win" / h).write_text(WIN if h == "windef.h" else "#include <windef.h>\n")
    for name in ("fex-xtajit64", "fex-xtajit-wow64"):
        fex = R / "build/src" / name
        inc = [T / "win", fex, fex / "FEXCore/include", fex / "External/fmt/include"]
        subprocess.run(["clang++", "-std=c++20", "-O1", "-w", "-DFMT_HEADER_ONLY", *[f"-I{i}" for i in inc], "-o", t + "/t", t + "/t.cpp"], check=True)
        print(name)
        sys.stdout.flush()
        bad |= subprocess.run([t + "/t"]).returncode
sys.exit(bool(bad))
