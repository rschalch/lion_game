# Bugs and performance issues: Closing Time (Godot)

Audit of `godot/` on 2026-11-15, branch `lowpoly-models` including the uncommitted puzzle and cage work, Godot 4.7.2.

- **Scope:** every script under `godot/scripts/`. The browser version (`src/`) was not audited, but the lion bugs B2, B3 and B10 are in `src/lion.js` too (same code, not run there).
- **Method:** code reading plus headless runs that load `main.tscn` and drive the game. Nothing was rendered, so GPU cost and anything visual is unmeasured.
- **Status labels:**
  - **Reproduced**: seen in a headless run of the real game.
  - **Read**: follows from the code, not run.
  - **Suspected**: plausible, needs a look in the running game.
- Line numbers are for the working tree on the audit date.

## Fix status (2026-11-15)

- **Fixed:** B1 to B21 and P1 to P9. `godot/tests/bugs_test.gd` reproduces B1 to B6, B10 to B12, P6 and P7 and passes. All 20 headless tests pass, and the screenshot tests now run headless (they skip the shot).
- **B9:** the relief maps now bake after the textures are drawn, the tiled textures are tagged, and the cache is keyed by the texture. They are a new Settings option, "Surface relief", **off by default**, because they change the look. They take effect after a restart.
- **B2 check:** four 15-minute undisturbed simulations had 1 to 2 s motionless each, against up to 937 s before. A watchdog now steps the lion out of blocked cells after 6 s without progress.
- **Performance, measured** (`tests/perf_test.gd` headless; `tests/perf_shots.gd` windowed):

| | Before | After |
| --- | --- | --- |
| `main.update` script time | 5.1 ms | 0.53 ms |
| Third-person camera | 63 ms | 0.07 ms |
| Door opens: rebuild + next search | 20 + 29 to 77 ms | 0.3 + 1 ms |
| Load | 6.7 s | 5.3 s |
| Restart | 6.4 s (scene reload) | 0.14 s (in place) |
| Materials in the drawn floors | 2,069 | 887 |

- **What changed for P3:**
  - Props that never flicker share one material per look.
  - Neon signs that don't flicker are on shared atlas pages.
  - Cars are GPU instances.
  - The car park is drawn only from itself or near its escalators.
  - Indoor draw distance is 170 m.
  - Batches now sit at their chunk centre. Before, every visibility range was measured from the world origin, so low geometry far from the mall centre could vanish.
- **Measured windowed:** 1,000 to 3,400 draw calls per view and 1,030 MB of video memory. There is no before figure for either, and the GPU frame time reads 0 on Metal, so GPU cost is still unmeasured.
- **Left as is:** flickering tubes and flickering neon signs keep their own materials, about 50 per floor, so they can flicker independently. The light pool costs 0.22 ms a frame.
- **Not ported:** the browser version (`src/lion.js`) still has B2, B3 and B10.

## Fix these first

1. **B1** E can't close the console or a puzzle panel: it reopens in the same frame.
2. **B2** The lion abandons escalator rides half-way, teleports and gets boxed in by the railings.
3. **B3** The lion kills through closed shutters.
4. **B4** The helicopter and fountain sounds stop after one pass of their loop.
5. **B5** Every restart leaks about 300 MB.
6. **P1** Third-person camera costs 63 ms a frame.

## Bugs

### High

#### B1. E closes the console or a puzzle panel, and it reopens in the same frame
- **Status:** Reproduced.
- **Where:** `scripts/game/main.gd:928-935` (`_unhandled_input`), `main.gd:1018` (`input.consume("KeyE")`), `scripts/game/game_input.gd:59`.
- **What happens:** `GameInput._input` records the E press in `pressed`. `Main._unhandled_input` then closes the console and sets the phase to "playing". In the same frame `update()` finds the "Use the operations console" prompt, consumes the still-pending E and opens it again. The footers say "Press E or Esc to step away" (`hud.gd:420`, `puzzle_panel.gd:65`), but only Esc works, and Esc also pauses.
- **Evidence:** player next to the console, console open, one E press: closed when the event was dispatched, open again one frame later. With the player moved 30 m away first, the same press closes it for good. The door keypad behaves the same way.
- **Fix:** erase the key from `input.pressed` when the console or panel handles it (for example `input.pressed.erase("KeyE")` in `closeConsole`).

#### B2. The lion abandons a link half-way, teleports and gets stuck
- **Status:** Reproduced.
- **Where:** `scripts/game/lion.gd:198` (`goTo` sets `trav = null`), `lion.gd:621` (the wander roar sets `trav = null`), reached from `hearNoise` (`:357-360`), `forceHunt`, `lightsOn` and `flee`.
- **What happens:** anything that calls `goTo` while the lion is on an escalator or the facade climb cancels the traverse. The lion keeps its mid-link x/z, its floor becomes `round(y / H)`, and `_hop` snaps its height to that floor. It is then standing inside the escalator's railing colliders, in nav cells marked blocked. Paths start from the nearest free cell on the other side of the railing, so it pushes against the barrier. Only FORAGE has a timeout (150 s); WANDER and INVESTIGATE have none.
- **Evidence:**
  - Lion half-way up the Level 5 to Level 6 escalator, then a noise or the wander roar: `trav` is null on the next frame, height jumps 3.48 m, and 180 s later it has moved 1.3 m and spent all 180 s in blocked cells.
  - Undisturbed 30-minute simulations (player far away, four seeds): 0, 135, 130 and 937 s spent motionless beyond a 20 s grace period, always next to an escalator on the top floors.
- **Fix:** don't clear `trav` in `goTo` or in the roar. Keep the new goal and let `_traverse` re-plan when the link ends (it already does this for a same-floor goal at `:309-311`; a goal on another floor needs `goTo(goal)` there). A general watchdog (no progress for some seconds, so move to the nearest free cell and re-path) would also cover other stuck cases.

#### B3. The lion kills through closed shutters and walls
- **Status:** Reproduced.
- **Where:** `scripts/game/lion.gd:432-434`.
- **What happens:** the kill check is distance only: same floor and within `headReach + 0.5` of the lion's centre. With the GLB model `headReach` is 1.62, so the radius is 2.12 m (2.52 m when charging). There is no line-of-sight or wall test, and no state test apart from FLEE and KILL. A lion walking past in the corridor kills a player standing just inside a locked store. It also kills while in RELOCATE, the retreat that the comment at `:702` describes as ignoring you, and with awareness at zero.
- **Evidence:** 40 closed shutters on Level 2, player 0.75 m behind the shutter, lion 0.95 m in front in WANDER with awareness 0: 40 of 40 go to KILL on the first update. RELOCATE at 1.2 m in the open also kills.
- **Fix:** add `nav.lineClear(pos.x, pos.z, p.pos.x, p.pos.z, nav.blocked, 0.0)` to the condition, and exclude RELOCATE if the retreat is meant to be safe.

#### B4. Looping sounds stop after one pass (helicopter about 2 s, fountains about 8 s)
- **Status:** Reproduced (by the audio review; I confirmed the code).
- **Where:** `scripts/audio/audio.gd:264-265` (`_voice`), `:536-541` (`_fountainVoice`), `:605-611` (`helicopter`), released at `:309`.
- **What happens:** `_voice` sets `endT` from the stream length. The fountain and helicopter set `loop = true` afterwards and leave `endT` alone, so `_updateVoices` releases them when the first pass ends. The rescue helicopter is silent for almost all of the finale.
- **Evidence:** fountain voice gone at 8.17 s, helicopter at 2.07 s, no voices left after 12 s.
- **Fix:** set `v.endT = 1e9` for looping voices.

#### B5. Every restart leaks about 300 MB
- **Status:** Reproduced.
- **Where:** `scripts/game/nav_grid.gd:396-423` (static `_pool`), `scripts/game/main.gd:166` (`reload_current_scene`).
- **What happens:** the ground floor's outdoor search keeps its own `AStarGrid2D` (1912 x 1912 cells) in a static pool, keyed by the NavGrid's instance id. After a restart the new NavGrid has a new id, so a new grid is created and the old one is never released. `NavGrid.releasePool()` exists but nothing calls it.
- **Evidence:** static memory 1639 MB, then 1968 MB after one restart and 2254 MB after two; pool entries 2, 3, 4.
- **Fix:** call `NavGrid.releasePool()` in `Main._exit_tree`.

### Medium

#### B6. Typing F or C in the login panel toggles the flashlight and crouch
- **Status:** Reproduced.
- **Where:** `scripts/game/player.gd:130` and `:136`, called from `main.gd:1013` in the "console" phase.
- **What happens:** `player.update` still runs while a panel is open and consumes F and C without checking `frozen`. A lion name with those letters switches the torch off behind the panel.
- **Evidence:** login panel open, F then C pressed: flashlight true to false, crouching false to true.
- **Fix:** skip both consumes when `frozen`, or clear `input.pressed` when the panel uses a key.

#### B7. Shop signs show another shop's name
- **Status:** Read (counts measured by the world review).
- **Where:** `scripts/world/textures.gd:802` (`n % (cols * rows)`), called from `scripts/world/world_parts.gd:147`.
- **What happens:** the sign atlas has 128 cells, and each shopping floor asks for 154 to 176. Requests past 128 redraw cells from 0, so the first 26 to 48 plain signs on each floor show a later shop's name.
- **Fix:** cache the UV rectangle per text in `SignAtlas.add` (names repeat, about 45 cells would do), or enlarge the atlas.

#### B8. The flare padlock riddle has more than one valid answer in about a quarter of games
- **Status:** Reproduced (brute force, by the puzzle review).
- **Where:** `scripts/game/puzzle_logic.gd:276-312`, `scripts/ui/puzzle_panel.gd:484-499`, text at `scripts/game/puzzles.gd:313`.
- **What happens:** uniqueness is only checked among codes with three different digits, but the wheels accept repeats and the riddle never says the digits differ. A code like 1-1-2 can fit every clue and be rejected.
- **Evidence:** 107 of 400 generated riddles have more than one consistent code over 000 to 999 (worst case 7).
- **Fix:** check uniqueness over all 1,000 codes, or add "all three numbers are different" to the riddle.

#### B9. `Gfx.enhanceMaterials` does nothing, so there are no normal or roughness maps
- **Status:** Read (0 of 3,134 materials have a normal map after the call, measured by the world review).
- **Where:** `scripts/game/gfx.gd:298-333`, called at `main.gd:76`.
- **What happens:** `_enhance` only touches materials with `uv1_scale != 1` or a texture with meta `"repeat"`. No code sets that meta, and the one scaled material (water) is transparent and skipped.
- **If you enable it:** it runs before the textures are drawn, so it would bake from placeholders; run it after `await Tex.finalize()`. The cache key is a texture instance id, which can be reused after a restart.

#### B10. The lion stalks forever when it can smell you but can't reach you
- **Status:** Reproduced in simulation; whether a player can get into such a spot in normal play is not established.
- **Where:** `scripts/game/lion.gd:481-482` (scent keeps `lostTime` at 0 in STALK), `:666` (`goTo(lastSeen)` fails), `:679` (the only exit needs `lostTime > 3.5`).
- **What happens:** within scent range and with no path to the player, the lion stands still in STALK with a null path and never gives up.
- **Evidence:** player placed inside a locked store on Level 2, lion in the staff corridor behind it, 6.5 m away: 1,113 s in STALK without moving, until the simulation ended. I teleported the player there; some stores have back doors (`world.gd:429`), so check whether one lets the player in where the lion's nav grid has no way through.
- **Fix:** count failed `goTo` calls in `_stalk` and drop to SEARCH after a few.

#### B11. Pausing with Esc from the console or a puzzle leaves the audio running
- **Status:** Read (the phase change was reproduced).
- **Where:** `scripts/game/main.gd:935`, compared with `:918`.
- **What happens:** that path sets the phase to "paused" and shows the pause screen without calling `audio.suspend()`, so lion sounds and music play behind "PAUSED".
- **Related:** `later()` (`main.gd:175`) uses scene-tree timers, but the tree is never paused, so delayed subtitles and callbacks keep firing on the pause and death screens.
- **Fix:** send this path through the same code as `_onLockChange`.

#### B12. A puzzle solve can land after the panel has closed
- **Status:** Read; the timing window was not reproduced.
- **Where:** `scripts/ui/puzzle_panel.gd:74-79`, `scripts/game/main.gd:734-750`, `main.gd:672`.
- **What happens:** `_solve` calls `onSolve` 0.9 s later whatever has happened since.
  - Killed in that window after the login puzzle: `puzzleSolved("login")` calls `openConsole()`, which sets the phase back to "console" during the death sequence.
  - Esc in that window: the console opens under the pause screen and the game runs behind "PAUSED".
  - The 0.2 s `later` in `installFuses` has the same shape.
- **Fix:** in the callback, return unless the phase is still "console" and the same panel is open.

#### B13. The radio reads "clear voice" on three frequencies but only one transmits
- **Status:** Read.
- **Where:** `scripts/game/puzzle_logic.gd:49-51`, `scripts/ui/puzzle_panel.gd:266` and `:406-407`.
- **What happens:** the clear state uses `s > 0.97`, and one step off gives 0.978. Transmit needs an exact match and otherwise answers "NO ANSWER" with a noise penalty.
- **Fix:** require `s >= 0.999` for the clear state, or accept one step either side on transmit.

### Low

#### B14. Settings
- **Status:** Read; the macOS part is Suspected.
- **Where:** `scripts/game/settings.gd:26-31`, `:55-60`, `:63-66`.
- **P key:** `quality.cycle()` never updates `settings.graphics`, so the next settings change reverts it, and it is never saved.
- **Config file:** a hand-edited `graphics=3` indexes past `QUALITY`; a non-integer `resolution` fails the typed assignment.
- **Windowed size:** height is 0.45 x usable width, taller than the screen above about 2.22:1 (ultrawide).
- **macOS (Suspected):** the window is resized straight after leaving full screen, while the transition is still animating, so the resize may be ignored.

#### B15. The chase music cue restarts after about 3 s of quiet, not 20 s
- **Status:** Reproduced (by the audio review).
- **Where:** `scripts/audio/music.gd:63-66` and `:80-81`, `main.gd:1077`.
- **What happens:** `Music.update()` adds 0.1 s per call and is called both by its own 100 ms tick and by `main.update` every frame. The browser version has the same double call.
- **Fix:** drop the call in `main.update`, or accumulate real `dt`.

#### B16. The helipad lamps never turn green after the flare
- **Status:** Read.
- **Where:** `main.gd:807` sets them green; `scripts/game/puzzles.gd:223-225` overwrites them with the yellow pulse every frame because `padLightsOn` stays true.

#### B17. The Play Zone light is in the car park
- **Status:** Read (the world review found it is the only one of 5,607 light sources off its floor).
- **Where:** `scripts/world/world_parts.gd:782` (`"y": 4.0`). Should be `f * C.H + 4`.

#### B18. Breaker, pipe and pattern puzzles are regenerated every time the panel opens
- **Status:** Read. May be intended.
- **Where:** `scripts/game/puzzles.gd:285`, `:300`; `scripts/ui/puzzle_panel.gd:356`.
- **What happens:** stepping away, or the lion arriving, discards progress and gives a new layout. The keypad, wires and code puzzles keep theirs.

#### B19. A roar can be cut off mid-clip
- **Status:** Suspected.
- **Where:** `scripts/audio/audio.gd:394-398`, `:447-452`; `scripts/game/lion.gd:966`.
- **What happens:** there are 8 lion buses. Chain and sniff sounds each take one, and a charge fires the chain on most strides. When the pool is empty the oldest voice is released with no fade, which is usually the roar.

#### B20. Screenshot tests hang when run headless
- **Status:** Reproduced.
- **Where:** `godot/tests/shot.gd:4` (`await RenderingServer.frame_post_draw`).
- **What happens:** that signal never fires with `--headless`, so any test that saves a screenshot waits forever. `settings_test` hung for over five minutes before I stopped it. Fifteen test scripts use `shot.gd`, and the README gives `--headless` as the way to run tests.
- **Fix:** return early from `save` when `DisplayServer.get_name() == "headless"`.

#### B21. Smaller items
- **Simon playback** (`puzzle_panel.gd:412-420`) advances on raw `dt`, so a hitch longer than 0.6 s can skip a pad. Suspected.
- **Esc while dying or winning** (`game_input.gd:60`) frees the mouse until the end screen.
- **`_finalize_textures`** (`main.gd:171-173`) calls `Tex.finalize()` without `await`, so it does nothing. Harmless.
- **`floorImages`** (`hud.gd:794`): nine full-size images kept and never read.
- **Dead code:** the glass branch of `breakDoor` and the shard loop (`main.gd:565-580`, `:599-605`) can't run now that exit glass doesn't break.

## Performance

`main.update` costs 5.1 ms a frame on the CPU in a headless run, standing in a ground-floor wing with the lion caged. That is script time only, with no rendering. The items below account for about 3.2 ms of it; the rest was not attributed.

### P1. Third-person camera: 63 ms a frame
- **Status:** Reproduced.
- **Where:** `scripts/game/camera_rig.gd:62-71`.
- **What happens:** the camera's wall check calls `Phys.pointBlocked` up to 28 times a frame with the floor's raw collider array (8,574 colliders on the ground floor), so every call scans them all.
- **Evidence:** `rig.update` takes 62.7 ms in third person, against 0.006 ms in first person.
- **Fix:** pass the floor's `ColliderSet` (`main.floorColliders[player.floor]`).

### P2. Far floors are shown and hidden again every frame
- **Status:** Reproduced.
- **Where:** `scripts/game/camera_rig.gd:30-38`, against `scripts/game/main.gd:939-943`.
- **What happens:** in first and third person the rig makes all nine floors visible, then `updateDecor` hides every floor more than two away. Each flip runs through about 1,000 to 1,500 nodes per floor, twice a frame.
- **Evidence:** `updateDecor` alone 0.18 ms; with `rig.update` before it, 1.38 ms. Likely more with a real renderer.
- **Fix:** let the rig touch visibility only in top-down mode, or on a mode change.

### P3. Draw calls: 16,937 mesh instances and 3,134 materials
- **Status:** Counts measured by the world review; frame cost not measured.
- **Where:** `scripts/game/main.gd:942`, `scripts/core/floor_builder.gd:89`, `scripts/world/world_parts.gd:155-164`, `scripts/world/world.gd:1006` and `:1241`.
- **What happens:**
  - Floors within two of the player are drawn: about 8,000 mesh instances around Level 2, plus the city's 5,118.
  - The 260 m draw distance culls almost nothing indoors, because the mall is 224 m in radius.
  - Each floor has 280 to 740 materials used by exactly one mesh: `plainSign` makes a new material per call, and every TV panel, arcade screen, faulty tube, vending front and freezer has its own.
  - The car park is 3.19 M triangles (about 1,500 cars) and is drawn from B1 up to Level 2. The city adds 2.78 M.
- **Fixes:** cache `plainSign` materials by text and colour; share one material for non-flickering emissive boxes; show one floor either side and hide B1 unless you are on it or on a ramp; bring the indoor draw distance down to about 150 m; simpler cars at a distance.

### P4. Linear scans over everything, every frame
- **Status:** Reproduced (timings per frame, headless).
- **What costs what:**

| Call | Time | Scans |
| --- | --- | --- |
| `computeEnv` (`main.gd:1127-1128`) | 0.62 ms | 2,292 lit zones |
| `currentInteraction` (`main.gd:508-513`, `nearDoor` `:544-550`) | 0.31 ms | 430 pickups, 1,024 doors |
| `LightPool.update` | 0.27 ms | 5,607 light sources, throttled |
| Pickup spin (`main.gd:1110-1112`) | 0.22 ms | all 430 pickups on every floor |
| `updateDecor` (`main.gd:963-971`) | 0.18 ms | 860 neon materials |
| `updateDoors` (`main.gd:595-598`) | 0.12 ms | 1,024 doors |

- **Fix:** bucket lit zones, pickups and doors by floor at start-up, and spin only the pickups on the player's floor within sight.

### P5. Fountain jets are animated on the CPU for all three fountains
- **Status:** Measured by the world review.
- **Where:** `scripts/world/world_parts.gd:458-476`, driven from `main.gd:946-953`.
- **What happens:** 0.24 ms per fountain per frame once ground power is on, for fountains 200 m apart. Update only the one near the player, or move the motion into a vertex shader.

### P6. Hitch when a door opens or the cage breaks
- **Status:** Reproduced.
- **Where:** `main.gd:559` (`rebuildNav`), called from `breakDoor`, `puzzleSolved("door")` and `endPrologue`.
- **What happens:** the ground-floor rebuild takes 20 ms, and the first path search after it takes another 29 ms indoors or 77 ms outdoors while the search view is rebuilt. Other floors: 9 ms and 20 ms. That is a 50 to 100 ms stall at the moment the lion breaks out.
- **Fix:** rebuild only the rows the door covers, or spread the rebuild over a few frames.

### P7. Start-up takes 6.7 s on the main thread, and so does every restart
- **Status:** Reproduced (6.7 s first load, 6.4 s per restart).
- **Where the time goes** (world review): city 1.86 s, shopping floors 2.25 s, car park 0.86 s.
  - `WP.car` is 0.45 ms each, about 1.1 s for 2,500 cars. Pre-merge a few variants or use a MultiMesh.
  - `WB.footprintEdges` takes 320 ms through about 200k lambda calls (`scripts/core/wb.gd:52-56`); `C.GROUNDS` already holds the raster.
  - `Geo.mesh_node` builds a GPU mesh for 1,514 nodes that are merged and freed straight away (`scripts/core/geo.gd:132`), 75 ms.
  - `Gfx.torchCookie` takes 87 ms and is rebuilt on every load.
- **Restart** is `reload_current_scene()` (`main.gd:166`), so the whole mall is rebuilt. Resetting game state instead would make it instant and would also avoid B5.

### P8. Memory
- **Status:** Baseline reproduced; the texture estimate is Suspected.
- Static memory is 1.6 GB in a headless run before any restart.
- 571 neon sign textures at 1024 x 256 (`scripts/world/textures.gd:740-780`): about 100 MB compressed by the world review's estimate, with a higher peak while they are uploaded uncompressed first.

### P9. The lion is animated every frame wherever it is
- **Status:** Read; cost not measured.
- **Where:** `scripts/game/lion.gd:1180` (`extra_cull_margin = 16384`, so it is never culled) and `_animate`, which poses the skeleton every frame even when the lion is several floors away.

## Not verified

- **City ground and the 260 m draw distance.** The world review predicted that the road, the long sidewalks and two lawns would vanish, because they are single meshes hundreds of metres across with a 260 m visibility range (`scripts/core/floor_builder.gd:109-112`, `scripts/world/city.gd:105`, `:136-138`, `:643-644`). A screenshot from an earlier session, taken on the boulevard at (60, -350) after that code was written, shows the road drawn. So it is probably not happening, at least there. Walk to the corners of the district and look.
- **Outdoor pop-in at 260 m** (`floor_builder.gd:11`): outdoor fog leaves about 16% visibility at that distance, so low geometry may pop.
- Nothing was run with a window or a sound device: real frame rate, audible clicks and the macOS full-screen transition are all unchecked.
- HUD layout at other aspect ratios was read, not looked at.

## Tests

Run headless with `godot --headless --path godot res://tests/runner.tscn -- res://tests/<name>.gd <out dir>`.

- **Pass (11):** `core_test`, `puzzle_logic_test`, `nav_test`, `player_test`, `lion_test`, `cage_test`, `world_test`, `audio_test`, `puzzle_ui_test`, `textures_test`, `cpu_test`. `lion_test` and `audio_test` print "resources still in use at exit" when they quit; that is the test not freeing what it loaded, not a game fault.
- **Hang headless (B20):** `settings_test`. The other tests that use `shot.gd` were not run for the same reason: `cage_shot`, `city_test`, `fs_test`, `game_test`, `gfx_visual_test`, `hud_test`, `lion_shot`, `models_preview`, `props_test`, `puzzle_shots`, `sign_test`, `visual_test`, `world_parts_test`, `world_shot`.
- No existing test covers B1 to B6. Each has a short reproduction in its entry that would make a regression test.

## Checked and found fine

- **Puzzle generators:** lights-out (3,000 scrambles), pipes (3,000 grids) and wiring (3,000 puzzles, each with exactly one solution) are always solvable. Only the flare riddle is ambiguous (B8).
- **Collision:** `ColliderSet` and `Phys` cost about 20 µs per `resolveCircle` on the ground floor.
- **Pathfinding:** warm searches take 0.8 to 3.3 ms; cross-floor route planning 1.9 ms.
- **Lion start-up:** the GLB load and the blood-painting pass are a few milliseconds.
- **Lion on open floors:** two 30-minute hunting simulations with the player in a corridor had no stuck episodes.
- **Restart:** no errors from pending timers, no orphan nodes, node and resource counts stable. Only the nav pool leaks (B5).
- **Audio engine:** players are pooled, synthesis runs once on a worker thread, suspend and resume cover everything, dB conversions are correct.
- **HUD:** per-frame cost is about 0.05 ms; text setters only update on change.
- **Static caches** (`Geo._cache`, `World.litCache`, `neonCache`, model materials) do not grow across restarts.
