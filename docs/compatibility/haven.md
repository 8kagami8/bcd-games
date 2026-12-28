# Haven: the movie is decoded, but the screen stays black

Haven (Steam 983970, 64-bit, Unity 2019.4). Observed on 2026-12-28 on an iPhone19,4.

**What fixed it:** `env.MADEIRA_D3D11_LOCAL_SHARE = 1` in the game's own settings, on top of the three video lines the game already had.
With the line added, the player reported that the movie, which had not been visible, was better.

This file records how that line was found, so that the next game with a black movie takes less time.

## The path of a movie in a 64-bit Unity game

A black movie looks the same whichever stage fails. Find the stage first.

| Stage | Where | What it needs | What the log shows |
| --- | --- | --- | --- |
| 1. Open the clip | winegstreamer, `wg_parser` | `env.MADEIRA_WG_64BIT = 1` | works: `[wg-parser] … connect container=mp4 … codec=h264`; fails: `WindowsVideoMedia error 0xc00d36bb` |
| 2. Decode | VideoToolbox | the same line | `[wg-parser] … first picture delivered (nv12 1280x720)` |
| 3. Convert, when the game asks for another format | msvproc, `winegstreamer_vproc_ios.c` | `env.MADEIRA_OPTIN_DLLS = msvproc` and `env.MADEIRA_WG_VPROC = 1` | works: `[vproc]` lines; fails: `WindowsVideoMedia error 0xc00d5212` |
| 4. Hand the picture to the game's renderer | DXMT, `src/d3d11/d3d11_texture_device.cpp` | `env.MADEIRA_D3D11_LOCAL_SHARE = 1` | with the line: `[local-share-nomach] …` when a texture made with a shared flag is shared in the process. **Without it, nothing** |

Stage 4 is the one to remember: when it fails, there may be no error at all.

## How the cause was found

1. **The report was "the movie probably fails to load".** The log said otherwise: the clip was opened (H.264, 1280x720, 110.8 s) and the first
   picture was delivered, with neither Unity error code. That ruled out stages 1 and 2 for the first picture.
2. **"No error" was not taken as "it works".** The log could not show whether a picture reached the screen, so the player was the one to
   say. They answered that nothing was visible: a failure after decoding.
3. **The repository was searched for Unity and video** (`recommended/recommendations.json`, `build/tools/gen-config-catalog.py`,
   `build/tools/autotune_rules.py`). It showed that Haven already had the three lines of Hollow Knight: Silksong, which cover stages 1 to 3,
   and that the catalog has a fourth switch whose note describes this symptom: "Hollow Knight's cinematics stayed black without it".
4. **Stage 3 was considered.** There was no `[vproc]` line, so BCD's converter left no trace of being used; but there was no
   `0xc00d5212` either, the error of a missing converter. Nothing pointed to a failure there.
5. **Stage 4 was the one left** that both matched the symptom and had no setting in Haven's list. It was a hypothesis, tested by adding that one
   line and starting the game again.

## Why the picture was lost

Unity decodes a movie on a Direct3D 11 device of its own, apart from the one that draws the game. It passes pictures between them with
`GetSharedHandle` and `OpenSharedResource`. Two cases in DXMT do not give it a usable handle by default:

- **A texture made without a shared flag:** `GetSharedHandle` answers `NULL`, as Windows does, and Unity's video output gives up.
- **A texture made with a shared flag, when there is no mach port for it:** the texture is made, but not shared.

With `MADEIRA_D3D11_LOCAL_SHARE = 1` both get a handle that is valid inside the process, and opening it makes a second texture over the same Metal
texture. The game's log shows the second case. The first case writes no line, so the log does not tell whether it happened too.

## Before and after

Same device, two starts a few minutes apart, the added line being the only change to the settings.

| | Without the line | With the line |
| --- | --- | --- |
| `d3d11.dll` | the default one | `[WineProc] MADEIRA_D3D11_LOCAL_SHARE=1: d3d11.dll -> d3d11-src.dll` |
| Clip opened, first picture delivered | yes | yes |
| Right after the first picture | no line about sharing | `[local-share-nomach] DeviceTexture: no mach port for a shared texture; sharing it within the process` |
| On the screen | nothing visible | better (the player's report) |

What this does not prove: the line also replaces the whole `d3d11.dll` with `d3d11-src.dll`, so the two effects were not separated.
`env.MADEIRA_D3D11_SRC = 1` alone would separate them.

## When another game has a black movie

1. Read the newest log of the game ("Reading logs from the device" in `AGENTS.md`):

   ```sh
   grep -aE "game-cfg\] env|\[wg-parser\]|\[vproc\]|WindowsVideoMedia|LOCAL_SHARE|local-share" <log>
   ```

2. Check in the `[game-cfg]` line which settings the session really had.
3. Find the last stage of the table that left a trace:
   - `0xc00d36bb`, or no `connect` line: stage 1. Set the three lines of stages 1 to 3.
   - `0xc00d5212`: stage 3. Set `MADEIRA_WG_VPROC` and, for a 64-bit game, `msvproc`.
   - `first picture delivered`, no error, and still black: try stage 4, `env.MADEIRA_D3D11_LOCAL_SHARE = 1`.
4. Ask the player what is on the screen. The log cannot show it.

Details that cost time:

- `MADEIRA_D3D11_LOCAL_SHARE = 1` is enough on its own for a 64-bit game: `WineProcessBridge.m` switches to `d3d11-src.dll` by itself. The catalog's note
  asks for `env.MADEIRA_D3D11_SRC = 1` as well. Do not set that to `0`: an explicit value wins, and the default DLL does not have the switch.
- Settings are read when the game starts. The game's own file is `Library/Application Support/GameConfigs/<hash>.cfg`; the log's `[game-cfg] … (read)`
  line names it.
- Keep the switch per game. It is off by default, differs from Windows' answer for textures without a shared flag, and changes the Direct3D 11 DLL.
