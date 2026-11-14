# Closing Time (Godot 4)

This is the Godot 4.7 version of Closing Time. It's a port of the browser game one folder up, which stays as it is. Layout, story, lion AI, sounds and controls are the same; see `../README.md` for the game itself.

## Run it

You can start it from the editor or from the command line:

- **Editor:** open this folder in Godot 4.7 and press Play (F5).
- **Command line:**

  ```bash
  godot --path godot            # play
  godot -e --path godot         # open the editor
  ```

The game opens full screen. **Settings** (on the start screen and the pause screen) has:

- **Display:** full screen or window.
- **Resolution:** the 3D render resolution. Auto follows the graphics quality: 1080p on High, 900p on Medium, 720p on Low. The image is upscaled with FSR, and the menus and text always stay sharp.
- **Graphics:** Auto, High, Medium or Low. Auto steps down if the frame rate stays low.
- **V-Sync** and **Film grain**. Film grain is off by default.

Choices are saved in `user://settings.cfg`.

The mall is generated from code at start-up, which takes about 6 s. Store signs and facades finish drawing during the first few seconds of play.

## What's different from the browser version

- **Rendering:**
  - Godot's Forward+ renderer with glow, SSAO, filmic tone mapping and fog.
  - Up to 32 real lights around you (the browser had 10).
  - The colour grade runs as a full-screen pass.
  - Geometry is merged per material in 96 m chunks.
  - Low props aren't drawn beyond 260 m, where the fog has already hidden them.
- **Sound:** the same recordings. Godot's reverb replaces the browser's convolution reverb, and panning is plain stereo instead of HRTF.
- **Wayfinding signs:** a backlit direction sign hangs at the mouth of each wing where it meets the Grand Atrium, on every floor. It shows the floor and wing (for example "LEVEL 2 · WEST WING") and where each direction leads: the court, the atrium with the elevator and escalators, the main entrance, Operations and the roof access (`scripts/world/wayfinding.gd`).
- **Props:** low-poly models from Kenney's CC0 packs (furniture, nature, cars, food) replace the hand-built props: lounge sofas, palms and bushes in the planters, park trees, café tables and chairs, fruit on the market stalls, bins, tills, the cars, and the meat and can pickups. They're merged into the floor batches like the rest of the mall, so they add no draw calls (`scripts/world/models.gd`, credits in `assets/models/kenney/CREDITS.md`).
- **Pathfinding:** the lion's pathfinding uses Godot's native A* (`AStarGrid2D`). It is faster than the browser version and finds the same paths.

## Code

`PORTING.md` maps every browser module to its GDScript class. Function and field names match the JavaScript, so the two versions can be read side by side.

| Folder | What |
| --- | --- |
| `scripts/core/` | Config (`C`), utilities (`U`), collision (`Phys`, `ColliderSet`), geometry (`Geo`), materials (`Mat`), floor builder |
| `scripts/world/` | Mall (`World`, `WP`), city (`City`), procedural textures (`Tex`) |
| `scripts/game/` | `Main` (loop and story), `Player`, `Lion`, `LionModel`, `NavGrid`, `CameraRig`, `GameInput`, `LightPool`, `Gfx`, `TorchBeam`, `Quality` |
| `scripts/audio/` | `AudioEngine`, `AudioSynth`, `Music` |
| `scripts/ui/` | `Hud` |
| `tests/` | Headless and visual tests: `godot --headless --path godot res://tests/runner.tscn -- res://tests/<name>.gd` |

Asset credits are in `assets/audio/CREDITS.md` and `assets/fonts/CREDITS.md`.
