# Audio credits

## Lion recordings (`audio/lion/*.mp3`)

- **Source:** "Lion sound effect.wav" by Zagzav12, Wikimedia Commons (2012)
  https://commons.wikimedia.org/wiki/File:Lion_sound_effect.wav
- **License:** CC0 1.0 Universal (public domain dedication). Free for any use and no attribution is required, but we credit it anyway.
- **Processing:** the original 5 min 17 s WAV was cut into 15 clips, mixed down to mono, peak-normalized to −1 dBFS with short fades, and encoded as 128 kbps MP3.

| Clip | Source time (s) | Use in game |
| --- | --- | --- |
| roar1–roar4 | 30.2–41.8 | single roars (charge, startled by lights, death) |
| roar_seq_a, roar_seq_b | 30.1–44.6, 47.2–57.7 | full roaring bouts (distant roars, the opening, power restored) |
| grunts | 90.0–111.4 | the grunt series that follows a roaring bout |
| moan1, moan2 | 60.3–86.8 | long, low growl-moans |
| snarl1, snarl2 | 180.6–187.8 | close-range snarls (alert, stalking) |
| growl1–growl4 | 191.1–223.0 | growls (stalking, ambient) |

More clips cut from the unused parts of the same CC0 recording:

| Clip | Source time (s) | Use in game |
| --- | --- | --- |
| snarl3, snarl4, snarl5 | 0.75–4.5, 6.1–7.45, 13.2–15.0 | snarls |
| roar5 | 8.3–12.35 | a short snarling roar |
| huff1–huff3 | 16.6–27.7 | rasping huffs while it charges |
| grunts2 | 120.3–133.6 | a second grunt series after roaring bouts |
| snarl6, snarl7 | 136.0–140.6, 173.2–178.2 | snarl bouts |
| moan3–moan7 | 144.0–157.3 | short low moans (growl pool) |
| growl5–growl9 | 160.2–170.3, 225–232, 241–248, 258–265 | growls and long rumbles |

### Other lion recordings

| Clip | Source | License |
| --- | --- | --- |
| roar6, roar7 | "Lion raring-sound1TamilNadu178.ogg", a captive male lion, by தகவலுழவன், Wikimedia Commons. https://commons.wikimedia.org/wiki/File:Lion_raring-sound1TamilNadu178.ogg | Public domain |
| roar_far | "Lionroar.wav", a wild lion's roaring bout recorded at a distance, by Jonathan Growcott, Alex Lobora, Andrew Markham, Charlotte E. Searle, Johan Wahlström, Matthew Wijers and Benno I. Simmons, Wikimedia Commons. https://commons.wikimedia.org/wiki/File:Lionroar.wav | CC BY 4.0 |
| roar8, roar9, growl10 | "Lion Roar", "Roaring Lion" and "Lion Growling" by Mike Koenig, SoundBible.com. https://soundbible.com/1282-Lion-Roar.html, https://soundbible.com/1272-Roaring-Lion.html, https://soundbible.com/1483-Lion-Growling.html | CC BY 3.0 |

All were mixed to mono, high-passed (110 Hz on the windy zoo recording), peak-normalized to −1 dBFS with short fades, and encoded as 128 kbps MP3. `roar_far` is only used when the lion is more than 45 m away.

The remaining small effects (breathing, sniffing, the chain, clanks, the mall room tone) are still synthesized in `src/audio.js`.

## Music (`music/*.mp3`)

Composed for this game with **ElevenLabs Music** (`music_v2_5`), generated once on 2026-11-16 with the project's ElevenLabs account (Creator plan, which includes a commercial license). No attribution is required; credited here anyway. The prompts are in `tools/elevenlabs/music.json` and the processing in `tools/elevenlabs/post.py`: the four in-game layers were made to loop seamlessly (the last 4 s crossfaded into the start) and matched to the loudness of the tracks they replaced.

| File | Use in game |
| --- | --- |
| dread.mp3 | exploring in the dark |
| tension.mp3 | the lion is close or stalking |
| stalk.mp3 | the lion is loose and on your floor, within earshot |
| chase.mp3 | the lion is charging |
| sting.mp3 | the lion spots you |
| sting_good.mp3 | a success (power restored, a puzzle solved) |
| title.mp3 | the title screen (loops) |
| win.mp3 | the helicopter rescue |
| death.mp3 | caught |

The browser version (`/audio/music`) still uses Kevin MacLeod's tracks (incompetech.com, CC BY 4.0): "Lost Frontier", "Unseen Horrors", "Malicious", "Volatile Reaction" and "Hush".

## Voices (`voice/*`)

Spoken with **ElevenLabs** text to speech (`eleven_v4`), generated once on 2026-11-16 (Creator plan, commercial license). The lines and voices are in `tools/elevenlabs/voice_lines.py`, which also writes `voice/lines.json`, the index the game uses to find the clip for each subtitle.

| Folder | Who | ElevenLabs voice | Processing |
| --- | --- | --- | --- |
| you | the player, whispering | Chris | loudness-normalized |
| radio | the emergency dispatcher; the helicopter crew | Bella; Roger | radio band-pass, compression, soft clipping |
| pa | the mall's automated announcements (PA console) | Matilda | ceiling-speaker EQ; the hall echo comes from the game's reverb |

## AI lion growls (`lion/ai_growl_*.mp3`)

`ai_growl_hunt` and `ai_growl_long` are ElevenLabs sound effects (2026-11-16, commercial license). They were the two out of 16 generated lion sounds that passed a listening test; they join the real recordings in the hunting growl pools. Every other lion sound is a real recording (above).

## Footsteps (`audio/steps/*`)

| Folder | Source | License | Use in game |
| --- | --- | --- | --- |
| tile, tile_run, tile_sneak | ElevenLabs sound effects (2026-11-19, commercial license): walking, running and sneaking in sneakers on polished tile | ElevenLabs | mall corridors |
| store | ElevenLabs: walking on a shop's short-pile carpet | ElevenLabs | inside stores |
| metal | ElevenLabs: climbing a stopped metal escalator | ElevenLabs | escalators and ladders |
| gravel | "Walking Outside on Gravel" (R10-08), Red Library: Footsteps 1 (USC Cinema / Sunset Editorial), https://archive.org/details/Red_Library_Footsteps_1 | CC0 | the roof |

Individual steps were sliced automatically from the continuous clips (onset detection; for the ElevenLabs ones `python3 tools/elevenlabs/post.py steps`), levelled, and encoded as mono MP3.

## Interface sounds (`audio/ui/*`)

ElevenLabs sound effects (2026-11-19, commercial license; `post.py ui`): menu hover, select and back, picking something up, a new objective, keypad beeps, a code accepted or rejected, and the map.

## Break-in sounds (`audio/sfx/*`)

Kenney "Impact Sounds" (https://kenney.nl/assets/impact-sounds), **CC0**. The `impactGlass_heavy`, `impactGlass_medium` and `impactMetal_heavy` clips are layered for smashing glass doors and forcing shutters. The `impactSoft_heavy`, `impactSoft_medium` and `impactPunch_medium` clips, slowed down, are the lion tearing at its food and a pack of raw meat hitting the floor.

## Lion 3D model (`models/lion.glb`)

- **Source:** "Lion" by LostBoyz2078 (LostModels2025), https://sketchfab.com/3d-models/lion-fc6eeed56f6e44048be4e6051a77c072
- **License stated by the uploader:** CC BY-NC 4.0 (non-commercial only).
- **Warning:** the skeleton's names (`0000_AN_NPC_MNT_Lion`, a `Saddle` bone) suggest it was extracted from a commercial game, so the uploader may not have had the right to license it. It's fine for private play-testing. Replace it before the game is shared or sold. A clean alternative is "Lion" by daniel.jibi (CC BY 4.0, https://sketchfab.com/3d-models/lion-f94d39b60c5846148b63b523c8e85ed4), which would need rigging in Blender.
- `lion_v2.glb` is a modified copy of this model (subdivided, new eyes, eyelids, face bones and clips; built by `models/lion_v2/build/`). It is a derivative, so the same license and the same warning apply to it.
- The model's only clip is an idle loop. Walking, galloping, stalking, roaring and pouncing are driven on its skeleton by the game (`src/lion.js`).

## Fonts (neon signs, via Google Fonts)

Pacifico, Yellowtail, Monoton, Tilt Neon, Kaushan Script and Righteous, all under the SIL Open Font License 1.1, loaded from fonts.googleapis.com.

## Storm and glass (`weather/`)

ElevenLabs sound effects, generated once on 2026-11-19 (Creator plan, commercial license). The prompts are in `tools/elevenlabs/sfx_audition.json` and the processing is `python3 tools/elevenlabs/post.py storm`. `rain_in` and `rain_out` loop seamlessly (the last 2.5 s are crossfaded into the start). Every clip is loudness-normalized. The files are the shop-window smashes `glass_0..2` and the vending-machine pane `glass_small`. The thunder (`thunder_far_0..2`, `thunder_close_0..2`) is a second round from the same day (`tools/elevenlabs/thunder_audition.json`, deep booms and rolls; the first round's close claps sounded like sparks), low-passed at 5 kHz with a little extra bass.
