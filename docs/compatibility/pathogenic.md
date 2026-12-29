# Pathogenic: Godot refuses the Direct3D 12 device at start

Pathogenic (Steam 3808690, 64-bit, Godot 4). Observed on 2026-12-29 on an iPhone19,4, build 1023, started through BCD Dock.

**Setting:** `d3d12-typed-uav-load = 1`, in the recommended settings. **Not tried on a device yet:** what Godot needs after this check is unknown.

## What happened

The game shows the box "Unable to initialize video driver" ("Your video card drivers seem not to support the required Vulkan or Direct3D 12
version.") and ends with status 1. Godot tries three renderers in turn, and the log has a line for each:

| Renderer | What the log shows | Why |
| --- | --- | --- |
| Direct3D 12 | `ERROR: No support for Typed UAV Load Additional Formats has been found.` | the device is made, but BCD reports this option only on request |
| Vulkan | `ERROR: No instance extensions were found.` | Vulkan is off by default |
| OpenGL 3 | `ERROR: Failed to create native OpenGL window.` | `opengl32` is the GL-absent stub |

The box names the drivers, not the cause. The first error is the one to act on: the other two are fallbacks.

`d3d12-typed-uav-load` is off by default because reporting the option can move an engine that already runs onto other render paths
(`madeira-d3d12/src/pe/madeira_d3d12.c`). just volleyball Demo stopped at the same check and has the same line.

## What auto-tune does with it

The rule `d3d12-typed-uav-load-required` proposes the line for any game whose log has the first error. Three conditions let it speak in a
session like this one:

- **The close counts as a failure.** The game shows its box, ends, and the player closes the session. An error box that was up before the
  close, in a session below stage 4, makes the session "crashed" and not "quit", which would count as played.
- **`godot-vulkan-display-driver` stays silent.** Its signals (the box and the Vulkan error) are in this log too, and it has a higher priority,
  but experimental Vulkan is not the answer when the game tried Direct3D 12 first.
- **`d3d9-64bit-dxmt` stays silent.** The box contains "Direct3D", and the Dock's Steam client had probed Direct3D 9 before it.

Godot's source paths in the log can have backslashes (`drivers\d3d12\…`) or slashes (`drivers/d3d12/…`), depending on the game's build.
A rule's signal should name the function and the file, not the path.

## When another Godot 4 game shows this box

1. Read the engine's own lines in the newest log:

   ```sh
   grep -aE "\[guest-log\]|\[d3d12-caps\]|\[autotune\]" <log>
   ```

2. Act on the first error:
   - `No support for Typed UAV Load Additional Formats`: `d3d12-typed-uav-load = 1`. With the line in force the log has
     `[d3d12-caps] ml1970 typed-uav-load-additional=1`.
   - `swap_chain_resize` with `ERR_CANT_CREATE`, after `Not implemented`: the three composition lines of Slay the Spire 2
     (`env.MADEIRA_DXGI_SRC = 1`, `env.MADEIRA_DXGI_COMPOSITION = 1`, `env.MADEIRA_OPTIN_DLLS = dcomp`).
   - No Direct3D 12 error, only the Vulkan one: the game did not try Direct3D 12. See Find The Needle Demo in `recommended/recommendations.json`.
