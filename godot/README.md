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

**Save and load:** the pause screen has **Save game** and **Load saved game**. The title screen has **Continue saved game** and the end screen has **Load saved game**; these buttons only show once a save exists. There is one slot, `user://savegame.dat`, and each save replaces the last one. A save keeps the whole run:

- the story so far and the checkpoint
- where you are and which way you face, your battery, cans, fuses and meat
- the lion: caged or loose, where it is, how hungry and how angry it is, how full it is, and whether it knows you're there
- all ten puzzles, with this run's codes and how far you got in each, plus the clues you've read and the hints you've used
- the pickups still lying around, the shutters you forced, the lit floors and the elevator
- what's left in the kitchens, the meat you threw and the blood where it fed

You can't save while the lion is hunting you or within 25 m on your floor, while you're on a ladder, an escalator or in a moving elevator, or once the flare is lit. The pause screen tells you why. Code: `scripts/game/save_game.gd`, `saveGame` / `loadGame` in `scripts/game/main.gd`. Test: `tests/save_test.gd`.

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
- **Escape puzzles:** the emergency exits' glass is too thick to break, so there's no way out through the doors. Getting out takes ten puzzles in a row, each guarding the next step to the helicopter. The codes, names and layouts change every game:
  1. **Operations door keypad.** The code is the mall's opening date (DD MM), from the bronze plaque by the show stage.
  2. **Breaker panel.** Nine levers, and each one also flips its neighbours. Close them all.
  3. **Console login.** The password is the lion's name, on the *Wild Nights* poster by the cage.
  4. **Radio tuning.** Find the emergency frequency by ear. The signal meter steadies as you get close.
  5. **Security safe.** The combination is torn into three scraps on three floors. They're written as a number, in Roman numerals and in words.
  6. **Hatch hydraulics.** Rotate pipe valves until the pump reaches the hatch rams (top floor, by the ladder).
  7. **Roof hatch lock.** Use the keycard from the safe, then repeat the light pattern. A wrong press sets off a loud alarm.
  8. **Helipad lights.** Wire four cables to the right terminals using the logic note in the box lid.
  9. **Landing beacon.** Set the pilot's channel with four levers worth 8, 4, 2 and 1.
  10. **Flare locker.** A "crack the code" padlock riddle.

  Then fire the flare and hold out until the helicopter lands. A wrong keypad code or a wrong pattern makes noise the lion can hear. Code: `scripts/game/puzzles.gd` (story, props, clues), `scripts/game/puzzle_logic.gd` (rules and generators), `scripts/ui/puzzle_panel.gd` (the panels).
- **The lion (Godot only):** it starts locked in the *Wild Nights* show cage in the atrium. It paces, and when you come near it goes to the bars nearest you and holds there, crouched to spring, eyes on you, roaring every few seconds (it knows the bars are there, so it never walks into them); get within about 4 m and it strikes at the bars. The door gives way after a while; noise near the cage, getting too close, or the power coming back on make that happen sooner. If you are on the atrium floor within about 30 m when it gets out, it charges you (standing right outside the gate, it springs at you straight through it); otherwise it bolts for about 15 s to somewhere on that floor or the one above (a different spot each time), then starts hunting. Once out it never lies down or slows after a meal. It's starving and gets hungrier and angrier by the minute. Most kitchens are cleaned out (scraps at best, often nothing), so the meat you throw is its only real meal. Shine your flashlight on it from a balcony up to two floors above or below (through the atrium or a court well, standing at the railing) and it reacts like a big cat to something strange overhead: it freezes and stares up at the light for a moment, silent. Caged, it then paces under you with its eyes on you, growling, roaring now and then. Loose, it comes along its own floor stop-and-go, a few slow, low steps and a stop to look up again, to the nearest spot where it still sees the light. There it paces to and fro, looking up, growling, with a roar now and then. It never takes the escalators for it, since it doesn't know the way up. When the light goes it carries on to where it saw it, sniffs around and moves on. If it comes on you by surprise a few metres away, it's a shock for it too. It drops into a crouch facing you, ears back, snarling, and roars, without attacking straight away. Step in or run and it attacks. When the moment passes it decides: crouched low you look like prey, so it's likelier to attack; upright with the light in its eyes you're a threat it would rather avoid, so it often slinks off; otherwise it circles you with bluff lunges. Hunger and rage tip it toward attacking. Within arm's length (about 1.6 m) it lashes out at once. Code: `_standOffEnd` and `standOffOdds` in `lion.gd`. The line of sight across floors is `NavGrid.sightAcross`. Code: `scripts/game/lion.gd` (`cageIn`, `_caged`, `breakOut`), `_lightCue`, `_underLight`, `endPrologue` in `scripts/game/main.gd`. Tests: `tests/cage_test.gd`, `tests/cage_shot.gd`.
- **The lion model (Godot only):** `assets/lion_v2.glb` is an upgraded copy of `assets/lion.glb` (which stays as a fallback: delete `lion_v2.glb` to get the old one back). The body, head, tail and ears are subdivided once; the painted eye discs are replaced by eyeballs with upper and lower eyelids; and there are new face bones (`FX_Eye`, `FX_LidUp`, `FX_LidLow`, `FX_Brow`, `FX_Lip`, `FX_Ear`, `FX_Nose`). It carries 13 clips with the paws planted by IK: `idle walk stalk gallop crouch roar swipe_l swipe_r lunge pounce maul feed rear`. `scripts/game/lion_rig.gd` (`LionRig`) blends the clips, with the gait locked to the ground speed; `_poseV2` in `scripts/game/lion.gd` adds the head and eyes tracking you, blinking, the snarl, brows, ears, jaw and tail. To rebuild it, run the three steps in `../models/lion_v2/build/` with Blender (each file's header has its command line). Its voice has three moods (`AudioEngine.MOOD_*` in `scripts/audio/audio.gd`, picked by `_mood()` in `lion.gd`), each with its own recordings, pitch and mix. When it doesn't see you it makes low rumbles, moans and territorial roaring bouts, deeper and echoing through the mall. When it sees you it growls and snarls. When it's about to attack (the charge, the bluff lunges, the strikes at the cage bars, within about 6 m) it uses the harshest snarls and snarling roars, pitched up, louder, dry and close, and more often. The clips were sorted by measuring them: the calm ones are low and tonal, the furious ones bright and raspy. The kill is always a leap: from a charge it springs from up to 4.5 m out, keeping the speed of its run, and the pounce and maul play out while you die. Pose sheet: `tests/lion_v2_shot.gd`.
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
