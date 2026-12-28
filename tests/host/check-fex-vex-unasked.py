#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""vex-unasked: with AVX off, a 64-bit game's AVX instructions are decoded, while FEX still reports no AVX.

Compiles xtajit64's CPUFeatures.cpp and Frontend.cpp whole for this Mac, asks FetchHostFeatures for each case and
makes a decoder with the answer: a decoder without a VEX table refuses every AVX instruction (c000001d)."""
from pathlib import Path
import re, subprocess, sys, tempfile

R = Path(__file__).resolve().parents[2]
FEX = R / "build/src/fex-xtajit64"
OBJ = R / "build/obj/fex-xtajit64"
SRC = r"""
#include <ankerl/unordered_dense.h>
#include <functional>
#include <memory_resource>
#include <mutex>
#include <shared_mutex>
#define private public
#include "Interface/Context/Context.h"
#include "Interface/Core/Frontend.h"
#include "Interface/Core/X86Tables/X86Tables.h"
#undef private
#include <FEXCore/Debug/InternalThreadState.h>
#include <stdio.h>
#include <stdlib.h>
namespace FEX::Windows { class CPUFeatures { public:
  static FEXCore::HostFeatures FetchHostFeatures(bool, FEXCore::HostFeatures::HostTypeEnum, uint32_t); }; }
namespace FEXCore::Allocator {
void *aligned_alloc(size_t a, size_t s) { return ::aligned_alloc(a < 16 ? 16 : a, (s + 4095) & ~4095ul); }
void aligned_free(void *p) { ::free(p); }
void *malloc(size_t s) { return ::malloc(s); }
void free(void *p) { ::free(p); }
}
using Host = FEXCore::HostFeatures::HostTypeEnum;
static int bad;
static void check(const char *name, Host host, const char *avx, const char *unasked, bool reported, bool decoded)
{
  avx ? setenv("MADEIRA_FEX_AVX", avx, 1) : unsetenv("MADEIRA_FEX_AVX");
  unasked ? setenv("MADEIRA_FEX_VEX_UNASKED", unasked, 1) : unsetenv("MADEIRA_FEX_VEX_UNASKED");
  auto features = FEX::Windows::CPUFeatures::FetchHostFeatures(true, host, 1);
  /* the decoder reads two members of the context, the features and the address of its allocator */
  alignas(64) static char contextMem[sizeof(FEXCore::Context::ContextImpl)];
  alignas(4096) static char threadMem[sizeof(FEXCore::Core::InternalThreadState)];
  auto context = reinterpret_cast<FEXCore::Context::ContextImpl *>(contextMem);
  auto thread = reinterpret_cast<FEXCore::Core::InternalThreadState *>(threadMem);
  new (&context->HostFeatures) FEXCore::HostFeatures(features);
  *const_cast<FEXCore::Context::Context **>(reinterpret_cast<FEXCore::Context::Context *const *>(&thread->CTX)) = context;
  auto decoder = reinterpret_cast<FEXCore::Frontend::Decoder *>(aligned_alloc(64, (sizeof(FEXCore::Frontend::Decoder) + 63) & ~63ul));
  new (decoder) FEXCore::Frontend::Decoder(thread);
  const bool table = decoder->VEXTable == &FEXCore::X86Tables::VEXTableOps_AVX128 && decoder->VEXTableGroup == &FEXCore::X86Tables::VEXTableGroupOps_AVX128;
  const bool ok = features.SupportsAVX() == reported && (decoded ? table : !decoder->VEXTable && !decoder->VEXTableGroup);
  printf("%s %s: AVX reported %d, VEX table %d\n", ok ? "ok  " : "FAIL", name, features.SupportsAVX(), table);
  bad |= !ok;
}
int main()
{
  check("64-bit game", Host::Arm64ec, nullptr, nullptr, false, true);
  check("64-bit game, MADEIRA_FEX_VEX_UNASKED=0", Host::Arm64ec, nullptr, "0", false, false);
  check("64-bit game, MADEIRA_FEX_AVX=1", Host::Arm64ec, "1", nullptr, true, true);
  check("64-bit game, MADEIRA_FEX_AVX=2, UNASKED=0", Host::Arm64ec, "2", "0", true, true);
  check("32-bit game", Host::Wow64, nullptr, nullptr, false, false);
  return bad;
}
"""
with tempfile.TemporaryDirectory() as t:
    T = Path(t)
    (T / "t.cpp").write_text(SRC)
    clang = ["xcrun", "-sdk", "macosx", "clang++", "-arch", "arm64"]
    inc = [FEX / "FEXCore/include", FEX / "FEXCore/Source", FEX / "Source", FEX / "Source/Windows", FEX / "Source/Windows/Common", FEX / "FEXHeaderUtils",
           FEX / "CodeEmitter", FEX / "External/fmt/include", FEX / "External/range-v3/include", FEX / "External/unordered_dense/include",
           FEX / "External/xxhash", FEX / "External/vixl/src", FEX / "External/rpmalloc/rpmalloc", OBJ / "include", OBJ / "generated", OBJ / "FEXCore/include"]
    flags = ["-std=c++20", "-O1", "-w", "-DFMT_HEADER_ONLY", "-DFEX_IOS_HOST", "-DARCHITECTURE_arm64ec=1", "-DARCHITECTURE_arm64=1", *[f"-I{i}" for i in inc]]
    ec = ["-include", str(T / "ec.h")]
    (T / "ec.h").write_text('extern "C" unsigned char RtlIsEcCode(unsigned long long);\n')
    # the few Windows names CPUFeatures.cpp uses, the constants from the headers FEX and Wine have
    (T / "win/wine").mkdir(parents=True)
    names = re.compile(r"^#define (?:CPU_FEATURE|PF|PROCESSOR_ARCHITECTURE)_\w+[ \t]+\w+", re.M)
    consts = "\n".join(line for h in (FEX / "Source/Windows/include/winternl.h", R / "wine/include/winnt.h")
                       for line in names.findall(h.read_text(errors="ignore"))) + "\n"
    (T / "win/windows.h").write_text(consts + """#pragma once
#include <stdint.h>
typedef void *HKEY, *HANDLE, *HMODULE; typedef uint32_t DWORD, ULONG; typedef uint16_t USHORT; typedef int32_t NTSTATUS;
typedef uint64_t UINT64, ULONG_PTR; typedef unsigned char BOOLEAN;
#define WINAPI
#define HKEY_LOCAL_MACHINE nullptr
#define KEY_READ 0
#define TRUE 1
#define FALSE 0
#define STATUS_NOT_SUPPORTED ((NTSTATUS)0xc00000bb)
extern "C" long RegOpenKeyExA(HKEY, const char *, DWORD, DWORD, HKEY *), RegGetValueA(HKEY, const char *, const char *, DWORD, DWORD *, void *, DWORD *), RegCloseKey(HKEY);
typedef struct { USHORT ProcessorArchitecture, ProcessorLevel, ProcessorRevision, MaximumProcessors; ULONG ProcessorFeatureBits; } SYSTEM_CPU_INFORMATION;
""")
    for h in ("windef.h", "winternl.h"):
        (T / "win" / h).write_text("#include <windows.h>\n")
    (T / "win/wine/unixlib.h").write_text("""#pragma once
#include <windows.h>
typedef uint64_t unixlib_handle_t;
extern NTSTATUS (*__wine_unix_call_dispatcher)(unixlib_handle_t, unsigned int, void *);
""")
    wine = [f"-I{T}/win"]
    jobs = [("t", T / "t.cpp", []), ("f", FEX / "FEXCore/Source/Interface/Core/Frontend.cpp", ec), ("c", FEX / "Source/Windows/Common/CPUFeatures.cpp", wine)]
    procs = [subprocess.Popen([*clang, *flags, *more, "-c", "-o", str(T / (n + ".o")), str(s)]) for n, s, more in jobs]
    if any([p.wait() for p in procs]):
        sys.exit("FAIL: does not compile")
    objs = [str(T / (n + ".o")) for n, _, _ in jobs]
    # the rest of FEX, which this path does not depend on: a function that returns 0 for each missing symbol
    nm = lambda *a: set(subprocess.run(["xcrun", "nm", "-j", *a, *objs], capture_output=True, text=True, check=True).stdout.split())
    miss = sorted(n for n in nm("-u") - nm("-U") if re.search("FEX|fextl|LogMan|^_(Reg|Rtl)|wine", n))
    (T / "rest.c").write_text("".join(f'long r{i}(void) __asm__("{n}"); long r{i}(void) {{ return 0; }}\n' for i, n in enumerate(miss)))
    subprocess.run(["xcrun", "-sdk", "macosx", "clang", "-arch", "arm64", "-c", "-o", t + "/rest.o", t + "/rest.c"], check=True)
    subprocess.run([*clang, "-Wl,-dead_strip", "-o", t + "/t", *objs, t + "/rest.o"], check=True)
    sys.exit(subprocess.run([t + "/t"]).returncode != 0)
