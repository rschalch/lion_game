# Closing Time

A first-person survival-horror prototype for the browser. You're locked inside the Halvorsen Galleria at night, and a hungry lion has escaped from the evening's exotic animal show.

## The mall

The mall is cross-shaped, about 450 × 450 m (roughly 100,000 m² per floor), with seven shopping floors, an underground car park (B1) as big as the mall, and the roof. There are about 1,560 stores in total.

- **Galleries:** in each of the four corners between two wings there are two rings of L-shaped galleries (inner and outer) that connect the wings through openings in their store rows, so the floor plan has loops. Each gallery turns at a little corner plaza; on the outer ring these are café corners with a food kiosk and tables. Glass passages with moonlit windows link the inner corner plazas to the outer ring.
- **Department stores:** 8 on every floor, 24 × 63 m each, with an escalator inside linking pairs of floors. Each floor has different departments: cosmetics, fashion with racks, mannequins and fitting rooms, a wall of TVs, furniture, beauty, sports, toys. Some floors use these spaces for something else:

| Floor | Instead of a department store |
| --- | --- |
| Ground | Fresh Mart supermarket (aisles, glowing freezers, a butcher counter), The Food Hall |
| Level 3 | The Food Hall |
| Level 5 | Game On Arcade |
| Level 6 | Starlight Cinemas (four full-size auditoriums with 17 m screens and stadium seating), Pixel Palace arcade, The Food Hall |

- **Behind the shops:** a 3 m staff corridor runs behind the wing shops, with pipes, carts, crates and red emergency lamps. "Staff only" doors lead in from the mall, many shops have a back door into it (a way into locked stores), and it dead-ends at the bigger rooms.
- **Restrooms:** four per floor, with stalls, mirrors and a fluorescent tube that barely works.
- **Mezzanines and split levels:** every department store has a mezzanine gallery along one side, reached by a stair from the front hall. You can walk under it and climb onto it, and so can the lion (it takes the stairs). The food halls have a raised seating terrace with broad steps, the inner gallery corners have a stepped stone dais under the palm, and the cinemas rise row by row toward the back. You walk up and down steps without jumping.
- **Street furniture and broken lights:** bins, a few abandoned trolleys, vending machines, directories, CCTV domes and fire extinguishers; the floors are clean. Some lights are dying (dark, then a stutter of flashes) or strobing, even with the power off.
- **The city outside:** the windows are real glass now, and the city around the mall is real. On the ground floor the East, North and South Courts each have a locked glass emergency exit; smash one (loud) and you're out at street level. Around the mall are its surface car parks (dark: their light masts run on the mall's power), then a 110 m deep park all the way round (lawns and groves, three lamp-lit ring paths, lamps out on the lawns, ponds, bandstands, monuments and a fountain on the main entrance's axis), then a boulevard, a ring of city blocks cut by cross streets, and an outer street. There are lit shopfronts and windows, sodium and LED streetlights, blinking amber signals, parked cars and a bus at the stop opposite the main entrance. The lion follows you out, and back in. Every street out of the district ends at a police roadblock you can't cross, so rescue is still the only way out. From the upper floors and the roof you see the skyline under a city-lit sky.
- **Atrium bridges:** on Levels 1 to 6 a bridge crosses the atrium void, alternating direction from floor to floor.
- **Car park (B1):** under the whole mall, with lettered zones on the pillars, rows of parked cars (crouch behind them or climb on them), a car with its hazard lights still blinking, a locked street exit ramp in the East Court, and flickering emergency tubes. You reach it by the atrium and court escalators and the elevator.
- **Every floor looks different:**

| Floor | Theme | Corridor decor |
| --- | --- | --- |
| Ground | Market | Fruit stalls under awnings |
| Level 1 | Fashion | Mannequins on podiums |
| Level 2 | Tech | Video totems and cyan neon floor strips |
| Level 3 | Home | Furniture showrooms with lamps |
| Level 4 | Wellness | Reflecting pools |
| Level 5 | Sports | Bike racks and hoops |
| Level 6 | Food | Food trucks and string lights |

  Each floor also has its own floor and wall colours and light temperature.
- **Torch shops:** there's one outdoor and torch shop per floor, with a lit display of flashlights. Take one for a full battery. They're marked on the map.

- **Grand Atrium (centre):** a 72 × 72 m plaza with an open void through all seven floors under a skylight. It has crisscrossing escalators, a panoramic glass elevator, palms and big neon signs. The "Wild Nights" stage and the broken cage are on the ground floor.
- **Four wings:** 22 m wide, 144 m long corridors with twelve store slots per side, a mix of glass-fronted, shuttered and open stores. Many have neon signs and neon tube trims, and they stay lit during the blackout because they're on a separate circuit.
- **Four themed courts:** each has its own light well and skylight.

| Court | Ground floor | Other floors |
| --- | --- | --- |
| West | Entrance hall: the locked main doors, a fountain, an information desk with the evacuation map | Seating lounges |
| East | Garden court: trees, a pond fountain | Top floor: Food Court with neon stalls and tables. A second escalator bank |
| South | Fountain court with the big tiered fountain | Café tables. Top floor: Starlight Cinema marquee |
| North | Play Zone | Lounges |

- **Fountains:** they're still and dark during the blackout. When you switch a floor's lights on, their jets and underwater lights start.
- **Breaking in:** you can break into every closed store.

## Graphics

- **Post-processing:** 4x antialiasing, ambient occlusion (soft contact shadows in corners and under things), bloom on neon, lamps and flares, filmic tone mapping, and a colour grade (cool shadows, warm highlights, slight colour fringing at the edges that grows when the lion is close).
- **Materials:** floors, stone, tarmac, paving and grass get normal and roughness maps baked from their own textures, so tiles, grout and cracks catch the light. Shiny surfaces (polished floors, glass, chrome, car paint) reflect a dim mall-like environment.
- **Light:** the torch throws a real beam pattern (hot centre, ring, lens smudges), its cone shows in the air, and dust drifts through it. Outdoors and on the roof the moon casts shadows of trees, posts, you and the lion.
- **Cars** have proper bodies, glasshouses, lamps and wheel hubs.
- **Quality:** High has everything; Medium drops ambient occlusion and resolution; Low also drops moon shadows. Press P to choose, or let it step down automatically.

## Run it

It uses ES modules, so serve the folder instead of opening the file directly:

```bash
python3 -m http.server 8765
# then open http://localhost:8765
```

Three.js loads from a CDN. There's no build step. Play with headphones: the sound is a big part of the game.

## Controls

| Key | Action |
| --- | --- |
| WASD / mouse | Move / look |
| Shift | Sprint (loud; about 14 s of stamina) |
| C | Crouch on/off (quiet, hard to see behind counters) |
| F | Flashlight (a full battery lasts about 75 min; the lion sees it from far) |
| E / R | Interact / climb down a ladder |
| 1–8 | Choose a floor inside the elevator (1 = B1, 2 = G, …) |
| E (tap) | Smash a store's glass door. It's very loud |
| E (hold) | Force a store's steel shutter up. It takes a few seconds and makes noise |
| Space | Jump; in front of a counter, table, shelf, car or kiosk (up to about 2 m), climb onto it |
| Q | Throw a can to make a noise somewhere else |
| G | Throw raw meat: a hungry lion follows the smell and stops to eat |
| V | Switch camera: first person, third person, top-down |
| P | Graphics quality: High, Medium, Low (it also steps down by itself if the frame rate stays under 40) |
| M | Map, once you've found the evacuation map in the West Court: minimap around you, then the whole floor, then off |
| ` | Debug overlay (lion state, awareness, aggression, FPS) |

## Story and objectives

1. Wake up at 00:07 in a fitting room at Atlas Sports on the ground floor. You don't know about the lion yet: distant roars start once you're out in the corridors, and the torn-open show cage in the atrium tells you what's loose. The lion only starts roaming after that. Try the main entrance; it's locked. The evacuation map at the West Court information desk unlocks the map.
2. Reach the **Operations Room** on Level 2. It runs on emergency battery, which still powers the cameras and the PA.
3. Find **3 breaker fuses** in the open stores (the floors are random each run) and install them.
4. With power back, call for help on the **emergency radio**.
5. Unlock the **roof hatch** and climb the service ladder (East wing, north side, by the East Court) from Level 6 to the roof.
6. Fire the **flare** on the helipad, then survive about 100 seconds. The lion climbs the outside wall to get to you.
7. Get on the helipad when the helicopter lands.

Dying sends you back to the last checkpoint and keeps your progress.

## How the lion works (`src/lion.js`)

- **Senses:** in the dark with your flashlight off, it only sees you within about 6 m and smells you within about 10 m. Your flashlight is visible from about 45 m, and the moving beam draws it in even when it's facing away. It sees about 145° and has to have line of sight. Glass doesn't block its view. Your flashlight, lit areas and moving all make you easier to spot. Crouching behind low cover hides you. It hears footsteps (sprinting much more than walking), cans, elevator dings, ladders and PA announcements. Sound carries between floors, and best through the atrium.
- **Smell and close-range hearing:** darkness and crouching don't hide your scent or your breathing. The closer it gets, the faster it becomes sure where you are (about 3–4 m is dangerous, and the range grows as it gets hungrier and angrier). It also follows the scent trail you leave, for about the last minute.
- **Menace before the kill:** when it has you in sight, it often doesn't attack at once. It circles you about 5–6 m away, head low and eyes burning, snarling and roaring with rage, and sometimes makes a bluff lunge. Running or stepping closer triggers a real charge. Standing your ground with the flashlight in its eyes may make it back off. It circles and backs off less as it gets hungrier and angrier.
- **States:** wander → investigate → alert → stalk → menace (circling) → charge → tired → search. A charge is a short sprint that's faster than you, followed by a recovery period, which is your chance to break line of sight.
- **The hunt escalates:** once it has seen you, it "knows" you're there. Aggression rises each time it charges and when you restore power. Higher aggression means it's faster, hears from further away, roars more, searches longer and follows your scent to your floor more often.
- **Moves between floors:** there are two banks of escalators, and it walks them. It never uses ladders or the elevator. In the finale it scales the outside wall to the roof. It walks everywhere and only runs to attack.
- **It's nervous:** switching the lights on in its floor from Ops makes it bolt to a dark floor.
- **Its voice:** 41 real recordings in pools (roars, roaring bouts, grunt series, snarls, growls, moans, charging huffs), never the same clip twice in a row. Close up it's loud and dry, with chest-deep lows and the rasp up top; far away the highs fade and the mall's echo takes over; through floors it's muffled.
- **It's never quiet for long:** breathing, growls, claws on shutters and knocked-over displays are all positioned in 3D. On another floor they come through mostly as echo.

## Code structure

| File | Purpose |
| --- | --- |
| `src/config.js` | Layout constants: floors, store fronts, escalators, ladder, elevator, Ops, helipad |
| `src/world.js` | Builds the mall: wings (as rotated frames), plaza, courts, escalators, elevator, roof. Static geometry is merged per floor and material, and store doors are instanced |
| `src/city.js` | The city around the mall: car parks, streets, blocks of buildings, streetlights, roadblocks, the mall's outside walls. Always drawn; its colliders join the ground floor |
| `src/nav.js` | Per-floor A* grid, plus a route planner that chains escalators, ladders and the wall climb. On the ground floor, paths between inside and outside go through the smashed exits |
| `src/lion.js` | Lion AI and animation |
| `src/lionModel.js` | Fallback procedural lion model, used if `models/lion.glb` is missing |
| `models/lion.glb` | Rigged lion model. Its license is non-commercial and doubtful; see `audio/CREDITS.md` |
| `audio/lion/` | Real lion recordings (CC0, Wikimedia Commons). See `audio/CREDITS.md` |
| `src/player.js` | Movement, stamina, escalator ramps, scripted ladder and elevator moves |
| `src/cameraRig.js` | First-person, over-the-shoulder and top-down cameras. Top-down hides the floors above you |
| `src/gfx.js` | Rendering: 4x MSAA, ambient occlusion, bloom, colour grade, reflections, relief maps baked from the textures, the torch's beam and dust, the quality governor |
| `src/lights.js` | A pool of 8 real lights that follows the player across 100+ light sources |
| `src/audio.js` | Sound engine. Lion roars, grunts, growls and snarls are real recordings; footsteps, breathing, the chain and the ambience are synthesized. HRTF positioning, muffling through floors, mall-sized reverb |
| `src/music.js` | Adaptive score in three layers (dread, tension, chase), plus stingers |
| `src/hud.js` | Objectives, subtitles, minimap, Ops console UI |
| `src/main.js` | Game loop, story, interactions, elevator, finale |

## Ideas for next steps

- Hand-made props and textures (glTF) for stores, and a better lion model with skeletal animation
- More lures: meat from the butcher or grocery, alarms, sprinklers
- Other survivors (helpful or dangerous), and the story behind the show's organizers
- Hiding spots: lockers and under-counter spaces, with breath-holding
- Save system and difficulty settings
