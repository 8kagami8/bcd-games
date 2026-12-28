#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""yuv-blue: every packed layout of yuv2rgb_neon.S (ARM64EC) gives the colours the rgba one gives.

Assembles Wine's file for this Mac and converts one picture with it."""
from pathlib import Path
import subprocess, sys, tempfile

ff = Path(__file__).resolve().parents[2] / "wine/libs/ffmpeg"
SRC = r"""
#include <stdint.h>
#include <stdio.h>
/* the file reads its stack arguments from 8-byte slots, as Windows passes them */
#define F(name) int ff_yuv420p_to_##name##_neon(int w, int h, uint8_t *dst, int ls, const uint8_t *y, int ly, const uint8_t *u, int lu, \
    const uint8_t *v, int64_t lv, const int16_t *table, int64_t yoff, int64_t ycoeff) __asm__("ff_yuv420p_to_" #name "_neon");
F(rgba) F(bgra) F(argb) F(abgr) F(rgb24) F(bgr24)
int main(void)
{
    static uint8_t y[2][16], u[8], v[8], ref[2][64], out[2][64];
    static const int16_t table[4] = { 13075, -3209, -6660, 16525 };
    int i, bad = 0, blue = 0;
    for (i = 0; i < 16; i++) { y[0][i] = 40 + i * 11; y[1][i] = 210 - i * 9; }
    for (i = 0; i < 8; i++) { u[i] = 90 + i * 12; v[i] = 170 - i * 13; }
#define RUN(name, dst, bpp) ff_yuv420p_to_##name##_neon(16, 2, dst[0], sizeof(dst[0]), y[0], 16, u, 8, v, 8, table, 128, 9539)
#define CHECK(name, bpp, r, g, b) do { int wrong = 0; RUN(name, out, bpp); for (i = 0; i < 32; i++) { \
        uint8_t *a = ref[i / 16] + i % 16 * 4, *o = out[i / 16] + i % 16 * bpp; \
        wrong += a[0] != o[r] || a[1] != o[g] || a[2] != o[b]; } \
    printf("%s %s: %d of 32 pixels differ\n", wrong ? "FAIL" : "ok  ", #name, wrong); bad |= wrong; } while (0)
    RUN(rgba, ref, 4);
    for (i = 0; i < 32; i++) blue += ref[i / 16][i % 16 * 4 + 2] != ref[i / 16][i % 16 * 4];
    if (blue < 16) { puts("FAIL the picture has no colour to compare"); bad = 1; }
    CHECK(bgra, 4, 2, 1, 0); CHECK(argb, 4, 1, 2, 3); CHECK(abgr, 4, 3, 2, 1); CHECK(rgb24, 3, 0, 1, 2); CHECK(bgr24, 3, 2, 1, 0);
    return !!bad;
}
"""
with tempfile.TemporaryDirectory() as t:
    Path(t, "t.c").write_text(SRC)
    subprocess.run(["xcrun", "clang", "-arch", "arm64", "-w", "-I", str(ff), "-o", t + "/t", t + "/t.c",
                    str(ff / "libswscale/arm64ec/yuv2rgb_neon.S")], check=True)
    sys.exit(subprocess.run([t + "/t"]).returncode)
