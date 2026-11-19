# Bugs, performance, dead code and code quality: Closing Time (Godot)

Audit of `godot/` on 2026-11-19, then a fix pass the same day. The audit text below is kept as it was found; each item's **Status** line says what became of it, and the table under "Fix pass" sums it up.

- **What was audited:** the working tree on branch `lowpoly-models`: commit `f5decd0` plus the uncommitted work on top of it (99 changed files and the new weather, rain, lightning, player body and model files). Line numbers are for that working tree.
- **Method:** reading the scripts, `make test`, the suites outside its default list, the `lion_safe_spots.gd` tool, and a throwaway headless probe that loaded `main.tscn` and drove the game (deleted afterwards; its numbers are quoted below).
- **Read in full:** `main`, `save_game`, `player`, `player_body`, `weather`, `rain`, `lightning`, `game_input`, `camera_rig`, `light_pool`, `settings`, `quality`, `music`, `audio`, `gfx`, `hud`, `nav`, and `lion.gd` up to line 1919 (the AI; not the animation code after it).
- **Read as a diff only (against `f5decd0`):** `puzzles`, `puzzle_panel`, `config`, `floor_builder`, `textures`, `city`, `models`, `lion_model`.
- **Not read:** `world.gd` and `world_parts.gd` (the mall builder, 545 changed lines), `nav_grid`, `geo`, `puzzle_logic`, `synth`, `torch_beam`, and the browser version in `src/`.
- **Status labels:**
  - **Reproduced**: seen in a headless run of the real game.
  - **Read**: follows from the code, not run.
  - **Suspected**: plausible, cause or effect not established.
- Numbering continues from the last audit (B1 to B44, P1 to P15). New items are B45 to B57 and P16 to P18.

## Fix pass (2026-11-19)

The three days of uncommitted work were committed first as they were (`4419b5d`), so the fixes are a commit of their own. Line numbers in the audit text below are from before the fixes.

| Item | Done | Verified |
| --- | --- | --- |
| B45 escalator | `goTo` marks the route step when you're on that escalator (`rampChase`): no `_knowsWay`, no refusal in `_escBalk`, the short (charge) balk | `lion_safe_spots.gd`: 18, 14, 14, 14, 10, 28 deaths at the six spots (was 3, 0, 0, 2, 1, 19) |
| B46 city layer | `CITY_BIT` is layer 19 (`1 << 18`); ground-floor lamps add it to their mask from any floor | `bugs3`: layers differ; lion three floors up, 16 of 16 ground-floor lamps reach the city. Not looked at on screen |
| B47 thunder | `AudioEngine.thunder` returns while suspended | `bugs3`, with a control that thunder in play does make a voice |
| B48 `make test` | follows from B45 | `make test` passed in full (see Tests) |
| B49 2.0 m object | not reproduced: no change to the lion | 5 runs of 150 s on that object: 34, 28, 77, 32, 56 deaths. The audit's 0 was a chance run. `lion_safe_spots.gd` now starts the lion 8 m or more away (a start inside its reach killed you at every respawn: the 77-death runs) |
| B50 cans | landed cans kept in `_landedCans`, freed in `_resetRun` | `bugs3` |
| B51 stale suites | `player` checks y as `f * C.H + lift`; `perf` counts triangles of any mesh; `menu` checks the recorded hover sound; `fs`, `props`, `sign` default their folder; `player city cpu hud settings textures world menu perf` added to `TESTS` | each passes headless |
| B52 torch | hidden, and the fingers left alone, until `hasTorch` | `bugs3` |
| B53 save on furniture | `lift` saved and restored | `bugs3`: saved on a 1.9 m shelf, loaded on top of it, still there 1 s later |
| B54 night vision | off in `startDeath` and `win` | `bugs3` |
| B55 objective sound | `_obj` starts at `""`; `restartGame` calls `hud.resetObjective()` | `bugs3` (the restart half) |
| B56 fps | the counter and `quality.tick` get the raw `delta` | Read |
| B57 camera | the view before the death is put back on the respawn, with `hud.mode` | `bugs3` |
| B57 delayed calls | no save while a `later()` longer than 0.6 s is pending ("Not yet. Give it a few seconds.") | `bugs3` |
| B57 settings tests | `Settings.PATH` is a static var; `menu` and `settings` use files of their own | Read |
| P16 rain | drops hidden indoors when no open ground lies within the box's reach and no skylight above (`Rain._dropsSeen`, worked out per 4 m cell, 0.03 ms) | hidden at 18 to 31% of wander points on floors 1, 3, 7. Windowed, 1600 x 900 on this Mac, near a window: 92.4 fps with the drops, 91.8 without, so the rain costs nothing measurable here |
| P17 floor plans | each built the first time it is shown; one scratch image per colour shared by all floors | `hud` suite. Measured: 9 to 12 ms a mall floor, 26 ms the ground floor with the city, 87 ms all nine. So the load is 87 ms shorter and unseen floors hold no texture, at the price of a one-off hitch of that size the first time the map shows a floor |
| P18 path searches | no change (the audit found no problem) | |
| Dead code | all of the table removed; the flicker loops, the console "hatch" branch, the pause check, the `syncBody` and collider fallbacks, `Quality.resize`, `_cssColor` and the flash colour, the unused parameters. The PA fallback voice is rendered on first use, not at launch | `make test` |
| Code quality | `_showHatch`, `_showBreakers`, `_showFixtures`, `_showWorldState` used by the puzzles, `_resetRun` and `_applySave`; `throwMeat` and `throwCan` share `_throw`; comments corrected; `Hud.floor()` is `showFloor()`, the lion's local `m` is `memo`; `fz` set up in `setState` | `make test` |
| Code quality not done | `Player.floor` and `Lion.floor` kept (181 uses; the shadowing only matters inside those classes, which use `floorf`). Splitting `lion.gd` and `main.gd` and typing `G` and the other dictionaries not done: large refactors with no bug behind them, better as a task of their own | |
| Repository | work committed; the 26 screenshot and measuring tools moved to `godot/tests/tools/` | |

## Bugs

### High

#### B45. The lion mostly won't follow you onto an escalator (B23 has come back)
- **Status:** Fixed (see Fix pass).
- **Where:** `scripts/game/lion.gd:334-336` (`rampChase`), `:343` and `:361-372` (`_knowsWay`, `ESC_TAKE` 0.6, remembered for 20 s), `:601-610` (`_escBalk`, `ESC_REFUSE` 0.4), `:339`.
- **What happens:** the B23 fix sends the lion to the far end of the escalator you stand on. The newer "it doesn't know the building" rules still apply to that trip: it takes the escalator only 60% of the time (and keeps a "no" for 20 s), and at the foot it refuses 40% of the time and switches to SEARCH with `lastSeen` set to its own position. `rampChase` only skips the circling. The comment at `:378-380` says the escalator you are riding "it takes at once"; the code doesn't do that.
- **Evidence:** `tests/lion_safe_spots.gd`, player standing still on the Level 2 to Level 3 escalator, lion forced to hunt, 150 s per run:

| Position on the ramp | Lion starts | Deaths | Lion's time |
| --- | --- | --- | --- |
| 30% | below | 3 | investigate 68 s, charge 24 s |
| 30% | above | 0 | investigate 135 s |
| 50% | below | 0 | investigate 141 s |
| 50% | above | 2 | investigate 48 s, charge 42 s |
| 90% | below | 1 | investigate 100 s |
| 90% | above | 19 | kill 37 s, charge 32 s |

  The 2026-11-17 fix measured 12 to 36 deaths per spot. Since then the floors went from 7 m to 9 m and the escalators to 30 degrees (`config.gd:7`, `:114`), and the escalator-shy rules were added.
- **Fix:** when `rampChase` is set, skip `_knowsWay` and the refusal in `_escBalk` (carry a flag on the route step). Re-run `lion_safe_spots.gd` and expect deaths at all six spots.

#### B46. The lion and the city are on the same render layer
- **Status:** Fixed (see Fix pass). Was: Reproduced (light masks read from the running game; not looked at on screen).
- **Where:** `scripts/core/floor_builder.gd:123` (`CITY_BIT := 1 << 19`), `scripts/game/lion.gd:1870` (`LIGHT_LAYER := 1 << 19`), used at `scripts/game/light_pool.gd:170-171`, `scripts/game/main.gd:1746`, `:146`, `:151`.
- **What happens:** the B26 fix gave the city layer 20, which the lion already had. Every light rule written for the lion now also applies to the 6,968 city nodes:
  - Lamps on your own floor are masked off layer 20 unless the lion is on that floor. The 1,289 outdoor light sources on the ground floor light the street only while the lion is on the ground floor.
  - The lit-floor fill includes layer 20 whenever the lion's floor has its lights on, so the whole city is flood-lit again (B26) while the lion stands on any lit floor.
  - The stage light and the show spot always light city geometry in their range.
- **Evidence:**

| Situation | Result |
| --- | --- |
| `CITY_BIT` and `LIGHT_LAYER` | both 524288 |
| City nodes on that layer, lion nodes on that layer | 6,968 and 55 |
| You outside, lion on Level 3, Level 3 dark | fill lights off |
| You outside, lion on Level 3, Level 3 lit | fill lights on, mask includes the city |
| You at a ground-floor exit, lion on Level 3 | 0 of 13 active lamps reach the city layer |
| You at a ground-floor exit, lion on the ground floor | 13 of 13 do |

- **Fix:** give the city a bit of its own (bit 18 is free: floors use bits 1 to 9), add it to the mask of ground-floor lamps, and correct the comment at `floor_builder.gd:120-122`. Then look at a street with the lion upstairs and downstairs.

### Medium

#### B47. Thunder piles up on the title screen after a restart and all plays on Start
- **Status:** Fixed.
- **Where:** `scripts/game/main.gd:1505-1506` (the title screen runs `updateLights`), `:1786` (`updateWeather` calls `audio.thunder`), `scripts/audio/audio.gd:634-642`, `:279-298`.
- **What happens:** after a restart the audio engine is suspended, but the storm keeps striking on the title screen. Each thunderclap becomes a voice whose start time is "now" on a clock that is stopped, so none starts and none expires. Start resumes the clock and they all begin together. It doesn't happen on first launch (the engine isn't initialised yet, so `thunder` returns early).
- **Evidence:** restart, 5 simulated minutes on the title screen: 12 strikes, 12 voices queued; on Start, 12 voices playing in the same frame.
- **Fix:** `if suspended: return` in `AudioEngine.thunder` (or in `_route`, which covers any other sound asked for while suspended).

#### B48. `make test` fails about half the time
- **Status:** Fixed with B45. Was: Reproduced.
- **What happens:** `bugs2` check "B23 standing half-way up an escalator doesn't save you, lion starts below (not caught in 60 s)" failed in 2 of 4 runs. The cause is B45, not the test. The other 20 suites in the default list passed (one full run, 2 min 54 s).
- **Fix:** fix B45 first. If the check is still random afterwards, give it more than 60 s or seed the lion's dice.

#### B49. One 2.0 m object still makes you unkillable (B22, partly)
- **Status:** Not reproduced in five more runs (28 to 77 deaths each); no change made. Was: Reproduced on one object; cause Suspected.
- **Where (suspected):** `scripts/game/lion.gd:868` (`_wallBetween` treats any neighbour taller than what you stand on as a wall), `:1714` (the jump up after you is capped at 2.1 m and needs CHARGE or KILL within 2.4 m).
- **Evidence:** `lion_safe_spots.gd`, Level 2, 150 s each. Standing on the 2.00 m object at (169, -14): 0 deaths, lion in INVESTIGATE for 121 s, closest approach 3.08 m. Standing on 1.80 m and 1.90 m objects: 54 and 11 deaths. There is one 2.00 m object on that floor.
- **Fix:** find out why it never gets inside 3 m there (print `_wallBetween` and the path end for that spot) before changing anything.

#### B50. Thrown cans are never removed
- **Status:** Fixed.
- **Where:** `scripts/game/main.gd:605-609` (a landed can leaves `projectiles` but its mesh stays in the scene), `:1273` (`_resetRun` frees only cans still in the air).
- **What happens:** every can you throw stays on the floor for the rest of the session, across restarts and loads. A new run starts with the last run's cans lying around.
- **Evidence:** throw a can, wait 4 s, restart: the can's mesh is still in the scene tree.
- **Fix:** keep landed cans in a list and free them in `_resetRun` (the pattern `_remainsNodes` already uses).

#### B51. Stale test suites outside the default list
- **Status:** Fixed.
- **`player`:** 16 failures. Its reference values assume 7 m floors (`"y 18.0!=14"`, `tests/player_test.gd:8-9`, `:67-71`); floors are 9 m since `config.gd:7`.
- **`perf`:** two script errors: `surface_get_array_index_len` doesn't exist on `CylinderMesh` (`tests/perf_test.gd:21`), then a missing `meshes` key (`:51`).
- **`menu`:** 1 of 14 checks fails headless: "a move plays the menu tick (60 ms: already over by now)".
- **`fs`, `props`, `sign`:** crash without an output folder argument (`tests/fs_test.gd:9`, `props_test.gd:5`, `sign_test.gd:5`), as `settings` did in B34. `make test-fs` and the others don't pass one.
- **Pass:** `city`, `cpu`, `hud`, `settings`, `textures`, `world`.
- **Fix:** update `player` to `C.H`, repair or delete `perf`, default the folder in the three screenshot tools, and add the passing ones to `TESTS` (`Makefile:15`).

### Low

#### B52. In third person you hold a flashlight before you have found one
- **Status:** Fixed.
- **Where:** `scripts/game/player_body.gd:84` (the torch mesh is made once and never hidden), `:150` (fingers always curled round it), `:220`.
- **What happens:** `PlayerBody` never reads `player.hasTorch`. You wake without a flashlight, but the body in third-person and top-down view carries one.
- **Evidence:** third person, `hasTorch` false: the torch mesh is visible in the tree.
- **Fix:** `torch.visible = p.hasTorch` in `pose`, and curl the fingers only then.

#### B53. A save made standing on furniture loads you inside it
- **Status:** Fixed (height saved and restored).
- **Where:** `scripts/game/save_game.gd:44` (no check on `p.lift`), `:83` (height not saved), `scripts/game/main.gd:1329`.
- **Evidence:** saved on top of a 1.9 m shelf (0.9 m by 6.5 m). After the load: height 0, standing at the shelf's centre; one second later the collision code had pushed you 0.8 m out of its side.
- **Why it matters:** the side you come out of isn't chosen. Against a wall it may be the wrong side.
- **Fix:** refuse to save when `p.lift > 0.3`, or save and restore `lift`.

#### B54. Night vision stays on over the end screens
- **Status:** Fixed. (The goggles were in fact on through the "dying" phase, which does run `updateLights`; the `!= "dead"` check never fired.)
- **Where:** `scripts/game/main.gd:1755` (`player.nvg and G.phase != "dead"`), `:1501-1503`.
- **What happens:** `updateLights` doesn't run in the "dead" or "over" phases, so the goggles are never switched off there and that check never sees "dead". Die or win with the goggles on and the green tube view stays behind the end screen.
- **Fix:** switch them off in `startDeath` and `win`.

#### B55. The first objective plays the "new objective" sound
- **Status:** Fixed.
- **Where:** `scripts/ui/hud.gd:51` (`_obj = null`), `:815` (`if _obj != "": ui("objective")`).
- **What happens:** the comment says "not for the first one, as the game starts", but `null != ""` is true. It also plays on the first objective after a restart, because `_obj` keeps the last run's text.
- **Fix:** start `_obj` at `""` and reset it in `restartGame`.

#### B56. The debug overlay never shows less than 20 fps
- **Status:** Fixed.
- **Where:** `scripts/game/main.gd:1498-1500`.
- **What happens:** the frame counter adds up `dt` after it is clamped to 0.05 s. The automatic quality drop (`quality.gd:54-63`) is fed the same clamped value; it still triggers (20 is under its 40 fps line).
- **Fix:** count with the raw `delta`.

#### B57. Smaller items
- **Status:** all three fixed.
- **Camera stays in first person after a death** (`main.gd:1181`): `startDeath` forces first person and nothing restores your choice; the HUD's mode label isn't updated either (`hud.mode` isn't called). Read.
- **Delayed calls are not saved** (`main.gd:235-248`): a line or sound queued with `later()` when you save never happens after the load. Read.
- **The menu and settings tests write the real `user://settings.cfg`** and put it back at the end (`tests/menu_test.gd:20-21`, `:67-68`). A crash in between leaves the test's values as your settings. Read.

## Performance

No CPU problem in the game loop. What is open is GPU cost, which a headless run can't measure.

### Measured (headless, script time only)

| | Value |
| --- | --- |
| `main.update`, start of the game, lion caged | 0.79 ms average, 11.3 ms worst, 1 frame of 600 over 8 ms |
| `main.update`, map on | 0.78 ms average, 1.8 ms worst |
| `main.update`, hunted on Level 2 for 60 s | 0.82 ms average, 10.4 ms worst, 1 frame of 1,801 over 8 ms |
| `updateLights` | 0.149 ms a call |
| `updateDecor` | 0.081 ms a call |
| `markers`, `currentInteraction` | 0.042 and 0.043 ms a call |
| Mall build | 4.2 to 5.3 s; nav grids 0.12 s |
| Path search (`nav` suite, real floors) | 3.6 to 7.9 ms average, 61 ms worst |
| Scene nodes | 24,769 (15,108 with a visibility range) |
| Light sources | 5,397 |

### P16. The rain runs at full strength wherever you are above the car park
- **Status:** Done, and measured: no measurable cost on this Mac (see Fix pass). Was: counts Reproduced; GPU cost not measured.
- **Where:** `scripts/game/rain.gd:139` (40,000 particles), `:123-134` (two see-through cylinders, 65 m and 120 m in radius, 140 m tall), `:189` (3,686 particles on five skylights), `scripts/game/main.gd:1789`.
- **What happens:** the rain is on whenever you are not in the car park or the top-down view, including deep inside a wing with no window in sight. The drops are cut away under the roof in the fragment shader, so they are still simulated and submitted.
- **Fix options:** fewer drops indoors; hide the drops and curtains when you are further than the box's reach from any glass. Measure a windowed frame with the rain node hidden first, to see whether it matters.

### P17. Floor plans: 38.9 MB of textures, all built at load
- **Status:** Done: built on first use.
- **Where:** `scripts/ui/hud.gd:973-1003`.
- **What happens:** nine uncompressed RGBA floor plans at 2 px per metre are built at start. Only your floor's plan is ever drawn, and none until you pick up the map. Building them also makes one full-size scratch image per translucent colour per floor (`:989-990`).
- **Fix options:** build a floor's plan the first time it is shown; one scratch image reused across floors.

### P18. Path searches during a chase
- **Status:** No change needed today. Was: Read, with the `nav` suite's timings.
- **Where:** `scripts/game/lion.gd:1385` (STALK plans every 0.6 s), `:1513` (CHARGE every 0.25 s), `:760-763` (every noise it hears while calm plans a new path).
- **What happens:** a search costs 4 to 8 ms on average and up to 61 ms. The hunted run above had one 10 ms frame in 60 s, so this is not a problem today. It is the first place to look if a chase ever stutters.

## Dead code

**Status:** removed (see Fix pass), except the four "used only by tests".

Not referenced anywhere in `scripts/` or `tests/` (checked with a whole-word search over every script):

| Where | What |
| --- | --- |
| `scripts/core/geo.gd:20`, `:455` | `vcount`, `from_three` |
| `scripts/game/gfx.gd:313`, `:53` | `getIntensity`; `ssaoEnabled` is written and never read |
| `scripts/game/lion.gd:1209`, `:51`, `:54` | `floor_rand`, `chainT`, `snarlT` |
| `scripts/world/city.gd:29` | `_crossNear` |
| `scripts/ui/puzzle_panel.gd:41` | `isOpen` |
| `scripts/core/config.gd:159` | `FLOOR_THEME` |
| `scripts/world/wayfinding.gd:11` | `CORNER_NAME` |
| `scripts/world/world.gd:61` | `NEON_ICON_BY_FLOOR`, `ICON_RULES` |
| `scripts/game/nav_grid.gd:24` | `DIRS_NOTE` |

Used only by tests: `LightPool.activeCount`, `Tex.windowTexture`, `WP.jetPos`, `PuzzleLogic.wiresSolutions`.

Code that runs but can't do anything:

- **Flicker machinery.** Lamps and neon no longer flicker, but the loops remain. `light_pool.gd:89-90` walks the flickering lamps of five floors every frame; `_flick` (`:98-104`) returns at once after its first call per lamp. `main.gd:1487-1493` walks 396 neon entries every frame counting down `off`, which nothing sets above 0 (`:1264`, `:1778` only zero it). `flickT`'s random start value (`light_pool.gd:53`) is unused.
- **Console "hatch" action** (`main.gd:1000`): the button is always disabled (`hud.gd:1126`), so the branch can't be reached.
- **`updateWeather`'s pause check** (`main.gd:1786`): the function isn't called while paused.
- **`G.phase != "dead"` in `main.gd:1755`:** never evaluated in that phase (B54).
- **`Player.syncBody` fallback** (`player.gd:294-295`): the body is always a `PlayerBody`.
- **`CameraRig` collider fallback** (`camera_rig.gd:70`): `colliderSets` always covers every floor.
- **`Quality.resize`** (`quality.gd:48-49`): an empty function, called from `apply`.
- **`Hud._cssColor`** (`hud.gd:965-970`) and the colour argument of `flash` (`:859`): `flash` is only ever called without one.
- **The old synthesized PA voice** (`audio.gd:687-689`, `:936-940`, `:949-956`): five recorded announcements exist, so `chime` and `_garble` are only a fallback, yet the 5.15 s buffer is rendered at every launch.
- **Unused parameters:** `_pickWander(_p)`, `_huntTimer(dt, _p)` (`lion.gd:1186`, `:1213`), `_flick(s, _dt)`, `Gfx.updateAmbient(..., _pf)` (`gfx.gd:245`).

## Code quality

- **Three copies of "put the building in this state".** The hatch (`main.gd:1055`, `:1258`, `:1348`), the breaker lamps (`:948`, `:1259`, `:1349`) and the floor fixtures (`:996`, `:1254`, `:1363`) are each set in the puzzle code, in `_resetRun` and in `_applySave`. A new piece of state has to be added in three places; B50 is what a miss looks like. One function that applies world state from `G` and `puzzles` would replace them.
- **`throwMeat` and `throwCan`** (`main.gd:564-587`) are the same function with different numbers.
- **Wrong or stale comments:**
  - `floor_builder.gd:120-122` says the street's lamps still reach the city (they don't, B46).
  - `lion.gd:378-380` says it takes the escalator you ride "at once" (B45).
  - `camera_rig.gd:73` says "H is 7" (it is 9).
  - `main.gd:8` has two comments run together; the second belongs to `runId` on line 7.
- **Shadowed names:** the local `m` in `lion.gd:368` hides the lion's model dictionary `m`; `Player.floor` and `Hud.floor()` hide the built-in `floor()`.
- **File size:** `lion.gd` is 2,593 lines and `main.gd` 1,850. The cage, the food and forage code and the animation in `lion.gd`, and the finale, save and load, and elevator in `main.gd`, are separable.
- **Untyped state:** the run state `G`, doors, pickups, light sources and the lion's `men`, `circ`, `lad` and `fz` are plain dictionaries. A misspelt key is found only when that line runs.
- **`_frenzy` initialises itself by comparing `stateTime` with `dt * 1.5`** (`lion.gd:1162`). It works because of the order of calls in `update`; setting `fz` up in `setState` would not depend on that.

## Repository

- **Uncommitted work.** The last commit is from 2026-11-16. Since then: 99 tracked files changed (2,773 lines added, 934 removed) and 196 new files, among them `weather.gd`, `rain.gd`, `lightning.gd`, `player_body.gd`, the model packs and 26 test scripts. The 2026-11-17 bug fixes are part of this. None of it can be recovered from git.
- **Screenshot and probe tools mixed in with the suites** in `godot/tests/` (26 files that are neither in `TESTS` nor pass or fail). A `tests/tools/` folder would make it clear what `make test` is expected to cover.

## Status of the last audit's items

The 2026-11-17 fixes were made in the working tree and are uncommitted. This pass re-checked them only where noted.

| Item | Status now |
| --- | --- |
| B22 (tall shelf) | Holds at 1.8 m and 1.9 m (54 and 11 deaths in 150 s). One 2.0 m object still safe: B49. |
| B23 (escalator) | Regressed: B45. |
| B24 (neon pages dimmed) | Holds (`bugs2`: 0 of 8 pages changed in 20 s). |
| B26 (city flood-lit) | Fixed for the case it was written for; the new layer collides with the lion's: B46. |
| B28 (sounds into the next run) | Holds (`bugs2`). A new way in: B47. |
| B30 (shut in the elevator) | Holds (`bugs2`). |
| B34 (`make test`) | `world_parts` and `cage` pass. `make test` fails again for a new reason: B48. |
| B36 (map hints) | Code read, as described. |
| B25, B27, B29, B31 to B33, B35, B37 to B44, P10 to P15 | Not re-checked. The fix table of 2026-11-17 marked most of them "Not run". |

The full text of that audit is in `git show f5decd0:BUGS.md`; its fix table existed only in the uncommitted copy this file replaces.

## Not verified

- **Anything on screen.** No windowed run was made. B46's effect on the street, B52 and B54 were established from scene state and code, not seen.
- **Anything audible**, including how B47 sounds through the master compressor.
- **GPU cost** (P16), full screen, other resolutions.
- **The mall builder** (`world.gd`, `world_parts.gd`) and the files listed as not read above.
- **The lion's animation code** (`lion.gd` after line 1919).
- **Forage share (B27)** was not measured again.
- **The browser version.**

## Tests

- **After the fix pass:** `make test` runs 31 suites (the 21 before, `bugs3` and the nine from B51) and all pass. `bugs2` passed in four runs in a row, the escalator checks catching you after 12 to 34 s (the limit is 60 s). `save_test` now clears the lines still to come before it saves (B57).
- **Not run after the fixes:** anything windowed except the menu test and the rain measurement; the screenshot tools in `tests/tools/`.

The audit's findings, before the fixes:

- **`make test`:** 20 of 21 suites pass; `bugs2` fails in about half the runs (B48).
- **Outside the default list:** `city`, `cpu`, `hud`, `settings`, `textures`, `world` pass; `player`, `perf`, `menu`, `fs`, `props`, `sign` fail (B51).
- **No test covers** B46, B47, B50, B52 or B53. Each has a one-line check: compare the two layer constants; count `audio._voices` after a restart and five minutes of `updateLights`; look for the can's mesh after `restartGame`; `body.torch.is_visible_in_tree()` with `hasTorch` false; save with `player.lift` at 1.9 and read it back.
- **To re-measure B45 and B49:** `godot --headless --path godot res://tests/runner.tscn -- res://tests/tools/lion_safe_spots.gd` (about 3 minutes).
