#!/usr/bin/env python3
"""The import stubs the aux-IAT heal (build/ntdll-unix/ios_aux_iat_heal.h) looks for, in the shipped ARM64EC DLLs.

kernel32!timeGetTime calls QueryPerformanceCounter and QueryPerformanceFrequency through linker import stubs whose
AuxiliaryIAT slots are outside .text and whose main IAT slots are in the IAT directory, and ntdll exports both as x64
fast-forward thunks (ml943). The heal itself: tests/swift (AuxIatHealTests).
"""
from pathlib import Path
import struct

root = Path(__file__).resolve().parents[2]
k32 = (root / 'app/Madeira/arm64ec-windows/kernel32.dll').read_bytes()
ntd = (root / 'app/Madeira/arm64ec-windows/ntdll.dll').read_bytes()


def layout(pe):
    """The image as mapped (sections at their RVAs), its size and section table."""
    off = struct.unpack_from('<I', pe, 0x3c)[0]
    opt = off + 24
    nsec = struct.unpack_from('<H', pe, off + 6)[0]
    secs_at = opt + struct.unpack_from('<H', pe, off + 20)[0]
    size = struct.unpack_from('<I', pe, opt + 56)[0]
    hdr = struct.unpack_from('<I', pe, opt + 60)[0]
    image = bytearray(size)
    image[:hdr] = pe[:hdr]
    text = (0, 0)
    for i in range(nsec):
        name = pe[secs_at + i * 40:secs_at + i * 40 + 8].rstrip(b'\0')
        vsize, va, rsize, raw = struct.unpack_from('<IIII', pe, secs_at + i * 40 + 8)
        image[va:va + min(rsize, vsize or rsize)] = pe[raw:raw + min(rsize, vsize or rsize)]
        if name == b'.text':
            text = (va, vsize)
    return image, size, text


k32_img, k32_size, k32_text = layout(k32)
ntd_img, _, _ = layout(ntd)


def ddir(img, n):
    off = struct.unpack_from('<I', img, 0x3c)[0]
    return struct.unpack_from('<II', img, off + 24 + 112 + 8 * n)


def cstr(img, rva):
    return bytes(img[rva:img.index(b'\0', rva)]).decode()


def exports(img):
    """name -> RVA of an image's exports"""
    rva, _ = ddir(img, 0)
    n_names, funcs, names, ords = struct.unpack_from('<IIII', img, rva + 24)
    out = {}
    for i in range(n_names):
        o = struct.unpack_from('<H', img, ords + 2 * i)[0]
        out[cstr(img, struct.unpack_from('<I', img, names + 4 * i)[0])] = struct.unpack_from('<I', img, funcs + 4 * o)[0]
    return out


def iat_slot(img, dll, name):
    """the RVA of the main IAT slot of an import by name"""
    rva, _ = ddir(img, 1)
    while True:
        olt, _, _, dll_name, ft = struct.unpack_from('<IIIII', img, rva)
        assert ft, f'{dll}!{name} is not imported'
        if cstr(img, dll_name).lower() == dll:
            i = 0
            while (e := struct.unpack_from('<Q', img, (olt or ft) + 8 * i)[0]):
                if not e >> 63 and cstr(img, (e & 0x7fffffff) + 2) == name:
                    return ft + 8 * i
                i += 1
        rva += 20


FFS = bytes.fromhex('488bc448895820555de9')   # the x64 fast-forward thunk: mov rax,rsp; mov [rax+20h],rbx; push rbp; pop rbp; jmp rel32


def ffs_target(img, rva):
    assert img[rva:rva + 10] == FFS, f'x64 fast-forward thunk at {rva:#x}'
    return rva + 14 + struct.unpack_from('<i', img, rva + 10)[0]


def adrp_page(pc, insn):
    imm = (((insn >> 5) & 0x7FFFF) << 2) | ((insn >> 29) & 3)
    return (pc & ~0xFFF) + ((imm ^ (1 << 20)) - (1 << 20) << 12)


def bl_target(pc, insn):
    return pc + (((insn & 0x3ffffff) ^ 0x2000000) - 0x2000000) * 4 if insn >> 26 == 0x25 else None


words = lambda img, rva, n: struct.unpack_from('<%dI' % n, img, rva)
ntd_exports, k32_exports = exports(ntd_img), exports(k32_img)
iat, iat_size = ddir(k32_img, 12)
time_get_time = ffs_target(k32_img, k32_exports['timeGetTime'])
for name in ('QueryPerformanceCounter', 'QueryPerformanceFrequency'):
    function = ffs_target(ntd_img, ntd_exports['Rtl' + name])
    main_slot = iat_slot(k32_img, 'kernelbase.dll', name)
    stubs = []
    for pc in range(k32_text[0], k32_text[0] + k32_text[1] - 20, 4):
        s0, s1, s2, c0, c1 = words(k32_img, pc, 5)
        if ((s0 & 0x9F00001F) == 0x90000010 and (s1 & 0xFFC003FF) == 0xF9400210 and s2 == 0xD61F0200
                and (c0 & 0x9F00001F) == 0x9000000B and (c1 & 0xFFC003FF) == 0xF940016B
                and adrp_page(pc + 12, c0) + ((c1 >> 10) & 0xFFF) * 8 == main_slot):
            stubs.append((pc, adrp_page(pc, s0) + ((s1 >> 10) & 0xFFF) * 8))
    assert len(stubs) == 1, f'one import stub for {name}: {stubs}'
    stub, aux_slot = stubs[0]
    calls = [pc for pc in range(time_get_time, time_get_time + 0x100, 4) if bl_target(pc, words(k32_img, pc, 1)[0]) == stub]
    assert calls, f'timeGetTime calls {name} through its stub'
    assert iat <= main_slot and main_slot + 8 <= iat + iat_size, f'the main IAT slot of {name} is in the IAT directory'
    assert aux_slot % 8 == 0 and aux_slot + 8 <= k32_size, f'the AuxiliaryIAT slot of {name} is in the image'
    assert not k32_text[0] - 8 < aux_slot < k32_text[0] + k32_text[1], f'the AuxiliaryIAT slot of {name} is outside .text'
    print(f'PASS: timeGetTime+{calls[0] - time_get_time:#x} calls {name} through the stub at {stub:#x} '
          f'(AuxiliaryIAT {aux_slot:#x}, IAT {main_slot:#x}); ntdll has it at {function:#x}')
