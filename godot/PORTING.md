# Porting Closing Time to Godot 4.7

This file is the shared contract for the port. The browser version in `../src` is the reference and must not be modified. The Godot project lives here (`godot/`) and re-implements it module by module in GDScript.

## Goal

The game should play and read the same as the browser version: the same layout, numbers, AI, story and sound. Rendering uses Godot's renderer: real lights, glow, SSAO, fog and shadows.

Keep JavaScript identifiers as they are (camelCase function, field and dictionary-key names) so that modules written by different people fit together without a mapping table.

## Project layout

| Path | What |
| --- | --- |
| `project.godot` | Forward+ renderer. Autoloads: `C` (config), `U` (util) |
| `scripts/core/config.gd` | Autoload `C`, ported from `src/config.js`: every constant and function under the same name. For example `C.H`, `C.RAMPS`, `C.wingPt()`, `C.LAYOUT`, `C.outdoors()`, `C.CITY.side0`. Verified identical to JS |
| `scripts/core/util.gd` | Autoload `U`, ported from `src/util.js`: `U.clamp`, `U.lerp`, `U.approach`, `U.rand`, `U.pick`, `U.wrapAngle`, `U.shuffle`, `U.inRect`, `U.R`, `U.hypot`, `U.mulberry32(seed)` |
| `scripts/core/mulberry.gd` | `Mulberry`, a bit-exact mulberry32. **Where JS calls `rng()`, write `rng.next()`** |
| `scripts/core/phys.gd` | `Phys`, ported from `src/physics.js`: `resolveCircle` (**returns** the new Vector3), `pointBlocked`, `supportAt`, `obstacleAt` |
| `scripts/core/collider_set.gd` | `ColliderSet`, a grid index over a floor's colliders. `Phys` functions accept an Array or a ColliderSet |
| `scripts/core/geo.gd` | `Geo`: geometry with Three.js-identical parameters (see below) |
| `scripts/core/mat.gd` | `Mat`: materials with Three.js-style option dictionaries |
| `scripts/core/floor_builder.gd` | `FloorBuilder`, plus its inner class `Batch`. Ported from world.js |
| `scripts/core/frame.gd` | `Frame`, ported from world.js |
| `scripts/core/wb.gd` | `WB.bar`, `WB.rectMinus`, `WB.rampRect`, `WB.footprintEdges(inFn)` |
| `scripts/world/` | World generation: `world.gd` (`World`), `world_parts.gd` (`WP`), `city.gd` (`City`), `textures.gd` (`Tex`) |
| `scripts/game/` | `NavGrid` and `Nav` (nav.gd), `Lion` (lion.gd), `LionModel`, `Player`, `CameraRig`, `GameInput`, `LightPool`, `Gfx` / `TorchBeam` / `Quality` (gfx.gd), `Main` (main.gd) |
| `scripts/audio/` | `AudioEngine` (audio.gd), `Music` (music.gd) |
| `scripts/ui/` | `Hud` (hud.gd): all the HTML/CSS UI rebuilt with Control nodes |
| `assets/audio/...`, `assets/lion.glb` | Copied from the browser version. Credits are in `assets/audio/CREDITS.md` |
| `assets/fonts/` | Neon and sign fonts (Google Fonts, OFL) |
| `tests/` | `runner.tscn` and `runner.gd`, `shot.gd`, one test per module |

## Module map (JS → GDScript)

| JS | GDScript | Notes |
| --- | --- | --- |
| `world.js` lines 1–1143 | `World` in `scripts/world/world.gd` | `buildWorld(root: Node3D) -> Dictionary` (the `W` object), `makeMaterials`, `buildFloor`, streets, corners, links, anchors and interiors, plus `litMat`, `neonMat`, `neonSign`, `iconFor`. Module state lives in static vars: `World.SC`, `World.SD` and the caches |
| `world.js` lines 1144–2062 | `WP` in `scripts/world/world_parts.gd` | Every function from `decor()` to `buildOutside()`, including `car()`, `bench()` and `plainSign()`. They are static funcs with the JS names and parameters |
| `city.js` | `City` in `scripts/world/city.gd` | `City.buildCity(W, M, rng, root, edges)` |
| `textures.js` | `Tex` in `scripts/world/textures.gd` | Every export under the same name. Each returns a `Texture2D`. `Tex.SignAtlas` is an inner class. `Tex.NEON_FONTS` |
| `nav.js` | `NavGrid` (class) in `scripts/game/nav_grid.gd`; `Nav.planRoute`, `Nav.LION_LEAP` in `scripts/game/nav.gd` | |
| `lion.js` | `Lion` in `scripts/game/lion.gd` | `Lion.ST` holds the state constants |
| `lionModel.js` | `LionModel.buildLionModel()` | |
| `player.js` | `Player` in `scripts/game/player.gd` | `Player.P`, `Player.JUMP`, `Player.STEP` |
| `cameraRig.js` | `CameraRig`; `CameraRig.MODES` | |
| `input.js` | `GameInput` | Keeps the JS API: `down("KeyW")`, `consume("KeyE")`, `dx`, `dy`, `locked`, `lock()`, `unlock()`, `endFrame()`. It uses DOM `e.code` names |
| `lights.js` | `LightPool` | |
| `gfx.js` | `Gfx` (environment, post-processing, torch cookie), `TorchBeam`, `Quality` | |
| `audio.js` | `AudioEngine` | |
| `music.js` | `Music` | |
| `hud.js`, `index.html`, `style.css` | `Hud` (a CanvasLayer) | |
| `main.js` | `Main` on `scenes/main.tscn` | Game loop, story, interactions |

When one module calls another, use the class name and the JS function name, for example `WP.furnish(W, F, f, x0, s, style, M, rng, open, name)`. Parameters keep their JS order.

## Translation rules

- **Objects:**
  - Plain JS data objects become Dictionaries with the same keys, for example a collider `{minX, maxX, minZ, maxZ, top, opaque}` or a light source `{f, x, y, z, color, intensity, distance, on, ...}`.
  - Dot access works on Dictionaries (`c.minX`), but reading a missing key is an error. Use `c.get("off", false)` for optional keys.
  - JS classes become GDScript classes with `class_name`.
- **Vectors:**
  - `THREE.Vector3` becomes `Vector3`, and `Vector2` stays `Vector2`. These are **value types** in GDScript.
  - `a.copy(b)` becomes `a = b`.
  - A function that mutates a vector argument in JS must return the new value in GDScript.
  - Watch for JS code that keeps a reference to a vector and relies on later mutation, such as `this.target = lion.pos`. Use the owner object instead.
- **Colours:**
  - `THREE.Color` becomes `Color`.
  - Hex ints such as `0xff3fa4` become `Mat.col(0xff3fa4)`.
  - `color.multiplyScalar(k)` becomes `Color(c.r*k, c.g*k, c.b*k)`.
- **Randomness:**
  - `Math.random()` becomes `randf()`.
  - A seeded `rng()` becomes `rng.next()`.
  - Use `U.pick` and `U.shuffle` where the JS does.
- **Maths:**
  - `Math.hypot` becomes `U.hypot(a, b[, c])`.
  - `Math.min` and `Math.max` become `minf`/`maxf` or `mini`/`maxi`.
  - `Math.PI` becomes `PI`.
  - `%` on floats becomes `fmod`, and so on.
- **Integers:** watch out for integer division. `7 / 2` is 3 in GDScript. Use floats (`7.0 / 2`) where the JS relies on float division.
- **Geometry:**
  - `new THREE.BoxGeometry(w, h, d)` becomes `Geo.box(w, h, d)`. The same goes for `Geo.plane`, `Geo.cylinder(rt, rb, h, radial, hseg, openEnded, thetaStart, thetaLength)`, `Geo.cone`, `Geo.sphere(r, ws, hs, phiStart, phiLength, thetaStart, thetaLength)`, `Geo.circle`, `Geo.ring`, `Geo.torus`, `Geo.capsule`, `Geo.icosahedron`, `Geo.lathe` and `Geo.extrude(outline, depth, bevelThickness, bevelSize)`.
  - Custom `BufferGeometry` becomes `Geo.from_three(positions, normals, uvs, index)`.
  - `geo.translate`, `rotateX` and similar become `geo.transformed(Transform3D(...))`.
  - Merging becomes `g.append_geo(other)`. Scaling UVs becomes `g.scaleUV(su, sv)`.
  - Parameters, vertex layouts and UVs match Three's, and geometries are cached and shared, so never mutate one in place.
- **Meshes:**
  - `new THREE.Mesh(geo, mat)` becomes `Geo.mesh_node(geo, mat)`. This makes a MeshInstance3D with Three's XYZ Euler order and no shadow casting.
  - `mesh.castShadow = true` becomes `Geo.set_cast(mesh)`.
  - `new THREE.Group()` becomes `Geo.group()`.
  - `userData.dynamic = true` becomes `node.set_meta("dynamic", true)`. Other `userData` entries become node metas, or a Dictionary in `meta("ud")`.
  - `mesh.position.set(x, y, z)` becomes `mesh.position = Vector3(x, y, z)`. `mesh.rotation.y = a` works as is.
  - `B.add(mesh)` and `F.add(mesh)` merge static meshes into the batches and **free the node**. Never keep a reference to a mesh you added without `dynamic`.
- **Materials:**
  - `new THREE.MeshStandardMaterial({...})` becomes `Mat.std({...})` with the same keys.
  - `MeshBasicMaterial` becomes `Mat.basic({...})`. For neon and lamp materials that must bloom (`toneMapped: false`, or colours above 1), pass `glow = <multiplier>`.
  - `side: THREE.DoubleSide` becomes `side = "double"`. `blending: THREE.AdditiveBlending` becomes `blending = "additive"`.
  - Flickering signs that change their colour should use `Mat.set_brightness(mat, baseColor, k)` and `Mat.get_color(mat)`.
- **Textures:** `T.floorTexture(...)` becomes `Tex.floorTexture(...)` (Texture2D). `map.repeat.set(a, b)` becomes `repeat = Vector2(a, b)` in the material options.
- **Sprites, points and instanced meshes:**
  - Sprites become `Sprite3D` with billboard on.
  - Points become `MultiMeshInstance3D` of small quads, or `GPUParticles3D`.
  - `InstancedMesh` becomes `MultiMeshInstance3D`.
- **Text:**
  - Prefer `Tex` sign textures where the JS uses canvas textures.
  - `Label3D` is fine for new 3D text.
  - For the UI, use Controls.
- **Lights:**
  - World code records light sources as data (`W.lightSources`), exactly as in JS, using the JS intensity and distance numbers.
  - `LightPool` turns the nearest ones into real `OmniLight3D`s and owns the conversion from Three units to Godot energy.
  - Don't add real lights in world code unless the JS does.
- **Time:** `performance.now()` becomes `Time.get_ticks_msec()`.
- **Performance:**
  - GDScript is roughly 10–30x slower than V8 on tight loops.
  - Use typed arrays (`PackedFloat32Array`, `PackedByteArray`, `PackedInt32Array`), avoid allocating in per-frame code, and use native helpers (`AStarGrid2D`, `Geometry2D`, `Transform3D * PackedVector3Array`) for heavy work.
- **Style:** tabs for indentation, typed locals where easy, short comments as in the JS. Don't add features. Port faithfully, and note anything you had to change in your report.

## Ownership

Each port owns its files and edits only those. If you need a change in `scripts/core/`, make a minimal **additive** change (a new helper) and mention it in your report. Never change the behaviour of an existing helper. Don't touch the browser version (`../src`, `../index.html` and so on).

## Testing

- **Run a test:** `/private/tmp/claude-501/-Users-rbs-Projects-leon-game/4ad12d2a-82b2-4943-a9a8-dbf058d2573c/scratchpad/gd.sh <timeout-s> --headless res://tests/runner.tscn -- res://tests/<your_test>.gd [args]`.
  - The script you pass must `extends RefCounted` (or Node) and define `func run(root: Node, args: Array)`. `run` may `await`, and returns an exit code.
  - `gd.sh` always passes `--audio-driver Dummy`. **Every run must stay muted.**
- **Visual checks:** drop `--headless`, add `--resolution 1280x720`, and save a screenshot with `await load("res://tests/shot.gd").save(root, "<png path>")`. Windowed runs pop up a window on the user's screen, so keep them short and few.
- **Before re-importing:** if you added assets, run `gd.sh 120 --headless --import` first.
- **Godot itself:** Godot 4.7.2 is on PATH as `godot`. Check API details against the 4.x docs when unsure.
