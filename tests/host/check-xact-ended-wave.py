#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""xact-ended-wave: a cue's properties while its sound still plays and the wave of one of its tracks has ended.

FACTCue_GetProperties divided by the sample rate of the wave that was not there, which stopped Resident Evil 4 (2005). Compiles FAudio (wine/libs/faudio)
for this computer; Windows and FAudio's platform layer are stand-ins. From Madeira's check of the same name (willfaust/Madeira 6843776)."""
import os, pathlib, shutil, subprocess, sys, tempfile

FAUDIO = pathlib.Path(__file__).resolve().parents[2] / 'wine/libs/faudio'

WINDOWS = '''#pragma once
#include <string.h>
typedef void *HANDLE; typedef unsigned long DWORD; typedef struct { int x; } CRITICAL_SECTION; typedef struct { int x; } GUID;
#define lstrcpynA strncpy
'''
MAIN = r'''
#include "FAudioFX.h"
#include "FACT_internal.h"

void FAudio_PlatformAddRef(void) {}
void FAudio_PlatformRelease(void) {}
void FAudio_PlatformInit(FAudio *a, uint32_t f, uint32_t i, FAudioWaveFormatExtensible *m, uint32_t *u, void **d) {}
void FAudio_PlatformQuit(void *d) {}
uint32_t FAudio_PlatformGetDeviceCount(void) { return 0; }
uint32_t FAudio_PlatformGetDeviceDetails(uint32_t i, FAudioDeviceDetails *d) { return 1; }
FAudioThread FAudio_PlatformCreateThread(FAudioThreadFunc f, const char *n, void *d) { return NULL; }
void FAudio_PlatformWaitThread(FAudioThread t, int32_t *r) {}
void FAudio_PlatformThreadPriority(FAudioThreadPriority p) {}
uint64_t FAudio_PlatformGetThreadID(void) { return 1; }
FAudioMutex FAudio_PlatformCreateMutex(void) { return NULL; }
void FAudio_PlatformDestroyMutex(FAudioMutex m) {}
void FAudio_PlatformLockMutex(FAudioMutex m) {}
void FAudio_PlatformUnlockMutex(FAudioMutex m) {}
void FAudio_sleep(uint32_t ms) {}
void FAudio_Log(char const *msg) {}
uint32_t FAudio_timems(void) { return 0; }
FAudioIOStream *FAudio_memopen(void *mem, int len) { return NULL; }
uint8_t *FAudio_memptr(FAudioIOStream *io, size_t offset) { return NULL; }
void FAudio_close(FAudioIOStream *io) {}

static void *FAUDIOCALL get(size_t n) { return malloc(n); }

int main(int argc, char **argv)
{
	const char *mode = argv[1];
	/* 44100 Hz mono 16 bit, 2 s; 22050 Hz stereo 16 bit, 1 s, played twice */
	FACTWaveBankEntry entries[2] = {0};
	entries[0].Format.nChannels = 1; entries[0].Format.nSamplesPerSec = 44100; entries[0].Format.wBitsPerSample = 1;
	entries[0].PlayRegion.dwLength = 44100 * 2 * 2;
	entries[1].Format.nChannels = 2; entries[1].Format.nSamplesPerSec = 22050; entries[1].Format.wBitsPerSample = 1;
	entries[1].PlayRegion.dwLength = 22050 * 4;

	FACTAudioEngine engine = {0};
	FACTWaveBank bank = {0};
	FACTSoundBank sounds = {0};
	LinkedList list = { .entry = &bank };
	char *names[] = { (char *) "voices" };
	engine.pMalloc = get;
	engine.wbList = strcmp(mode, "bank-gone") ? &list : NULL;
	bank.parentEngine = &engine; bank.name = names[0]; bank.entries = entries; bank.entryCount = 2;
	FACTCueData data = { .flags = CUE_FLAG_SINGLE_SOUND };
	char *cues[] = { (char *) "cue" };
	sounds.parentEngine = &engine; sounds.wavebankNames = names; sounds.cues = &data; sounds.cueNames = cues; sounds.cueCount = 1;

	uint16_t indices[] = {0, 1};
	uint8_t banks[] = {0, 0};
	FACTEvent evt[2] = {0};
	FACTEventInstance inst[2] = {0};
	evt[1].wave.isComplex = true; evt[1].wave.loopCount = 1;
	evt[1].wave.complex.wave_count = 2; evt[1].wave.complex.wave_indices = indices; evt[1].wave.complex.wavebanks = banks;
	inst[1].valuei = 1;
	FACTWave waves[2] = { { .parentBank = &bank, .index = 0 }, { .parentBank = &bank, .index = 1 } };
	FACTTrackInstance tracks[2] = {0};
	for (int i = 0; i < 2; i++) { tracks[i].waveEvt = &evt[i]; tracks[i].waveEvtInst = &inst[i]; }
	if (!strcmp(mode, "playing") || !strcmp(mode, "one-ended")) tracks[0].activeWave.wave = &waves[0];
	if (!strcmp(mode, "playing")) tracks[1].activeWave.wave = &waves[1];
	if (!strcmp(mode, "no-wave")) { tracks[0].waveEvt = NULL; tracks[0].waveEvtInst = NULL; }

	FACTSound sound = { .trackCount = 2 };
	FACTSoundInstance playing = { .sound = &sound, .tracks = tracks };
	FACTCue cue = { .parentBank = &sounds, .data = &data, .playingSound = &playing };
	FACTCueInstanceProperties *p = NULL;
	FACTCue_GetProperties(&cue, &p);
	for (int i = 0; i < 2; i++)
	{
		FACTTrackProperties *t = &p->activeVariationProperties.soundProperties.arrTrackProperties[i];
		printf("%u ms %u ch; ", (unsigned) t->duration, (unsigned) t->numChannels);
	}
	return 0;
}
'''
BOTH = '2000 ms 1 ch; 2000 ms 2 ch;'
CASES = [('playing', BOTH, 'both waves play'), ('one-ended', BOTH, 'one wave has ended'), ('all-ended', BOTH, 'both waves have ended'),
         ('bank-gone', '0 ms 0 ch; 0 ms 0 ch;', 'the wave bank is gone'), ('no-wave', '0 ms 0 ch; 2000 ms 2 ch;', 'a track that plays no wave')]
bad = 0


def check(ok, what, got):
    global bad
    bad += not ok
    print(('ok   ' if ok else 'FAIL ') + f'{what}: {got}')


cc = os.environ.get('CC') or shutil.which('clang') or sys.exit('no C compiler')
with tempfile.TemporaryDirectory() as t:
    t = pathlib.Path(t)
    (t / 'windows.h').write_text(WINDOWS)
    (t / 'malloc.h').write_text('#include <stdlib.h>\n#include <alloca.h>\n')
    (t / 'main.c').write_text(MAIN)
    sources = [f for f in sorted((FAUDIO / 'src').glob('*.c')) if 'platform' not in f.name]
    # an arm64 Mac divides by zero without a fault, an x86 program does not
    built = subprocess.run([cc, '-std=gnu11', '-O1', '-w', '-DNDEBUG', '-DFAUDIO_WIN32_PLATFORM', '-fsanitize=integer-divide-by-zero',
                            '-fno-sanitize-recover=all', '-ftrivial-auto-var-init=zero', f'-I{t}', f'-I{FAUDIO}/include', f'-I{FAUDIO}/src',
                            *map(str, sources), str(t / 'main.c'), '-lm', '-o', str(t / 'cue')], capture_output=True, text=True)
    if built.returncode:
        sys.exit('does not build:\n' + built.stderr[-3000:])

    def run(mode, **env):
        r = subprocess.run([str(t / 'cue'), mode], env={**os.environ, **env}, capture_output=True, text=True)
        return r.stdout.strip() if r.returncode == 0 else 'stopped' if 'division by zero' in r.stderr else f'exit {r.returncode}'

    for mode, want, what in CASES:
        got = run(mode)
        check(got == want, what, got)
    for mode, want in (('playing', BOTH), ('all-ended', 'stopped')):
        got = run(mode, MADEIRA_XACT_ENDED_WAVE='0')
        check(got == want, f'{mode}, MADEIRA_XACT_ENDED_WAVE=0', got)
sys.exit(bool(bad))
