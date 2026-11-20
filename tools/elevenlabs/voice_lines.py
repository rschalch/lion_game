#!/usr/bin/env python3
"""Every spoken line in the Godot game, and what the voice actor says for it.

    python3 tools/elevenlabs/voice_lines.py

writes
  - tools/elevenlabs/voice.json              the ElevenLabs request list for gen.py
  - godot/assets/audio/voice/lines.json      the game's index: subtitle text -> clip

The game finds a clip by the subtitle it is about to show (scripts/audio/voice.gd), normalized the
same way as norm() below, so the say() calls in the scripts don't change. When you edit a line in
the game, edit it here too and re-run this, then gen.py (only the changed clips cost credits).

Lines whose text changes each game (lion name, beacon channel, fuse floors) are listed once per
possible value. The door code is not: that line has a regex entry and its clip leaves out the digits.
"""
import itertools
import json
import os
import re

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))

# voices (picked by ear from auditions, 2026-11-16)
PLAYER = "iP95p4xoKVk53GoZ742B"    # Chris, whispered with [whispers]
DISPATCH = "hpp4J3VqNfWAUOO0d1Us"  # Bella, emergency dispatcher
PILOT = "CwhRBWXzGAHq8TQ4Fs17"     # Roger, the helicopter crew
PA = "XrExE9yKIg1WjnnlVkGX"        # Matilda, flat automated announcements
FLAT = {"stability": 1.0, "similarity_boost": 0.8, "style": 0.0}

W = "[whispers]"


def norm(s):
    s = re.sub(r"<[^>]*>", "", s).lower()
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


lines = []  # (id, group, who, subtitle, spoken, voice, settings)


def you(id, sub, spoken=None, tag=W):
    spoken = spoken if spoken is not None else re.sub(r"<[^>]*>", "", sub).replace("…", "...")
    lines.append((id, "you", "you", sub, f"{tag} {spoken}", PLAYER, None))


def radio(id, sub, spoken=None, voice=DISPATCH, tag=""):
    spoken = spoken if spoken is not None else sub.replace("…", "...")
    lines.append((id, "radio", "radio", sub, (tag + " " + spoken).strip(), voice, None))


# ---------------------------------------------------------------- the player (main.gd, puzzles.gd)
you("seen_1", "It saw me. It <b>knows</b> I'm here.", tag="[whispers, panicked]")
you("seen_2", "Break line of sight. Crouch. Stay out of the light.")
you("eating_1", "That sound… tearing. Wet. It's <b>eating</b>.")
you("eating_2", "Whatever it found, it's busy with it. Now's my chance to slip past.")
you("glass", "These door glasses are too thick to break.")
you("fuse_first", "A breaker fuse… This could get the power back. The breakers must be in Operations.")
you("battery", "A fresh one. Full charge. Bright.")
you("map", "Evacuation plan. Every floor, every exit. Finally I know where I am.")
you("meat_1", "Raw meat. Still cold.")
you("meat_2", "If that thing is as hungry as it sounds, it would follow this smell anywhere. Throw it, then go the other way.")
you("locked_1", "Locked down. Steel shutters, all the way.")
you("locked_2", "There's an operations room on Level 2. Security, power… a phone, maybe.")
you("locked_3", "I don't know this place at night. There's usually an evacuation plan by the main doors.")
you("roof_1", "Fresh air. City lights everywhere… and no one can hear me.")
you("roof_2", "The helipad is at the east end. Lights, beacon, flare.")
you("fuses_all_1", "All three in. Still dark.")
you("fuses_all_2", "The breakers have tripped all over the board. I have to reset them.")
you("fuses_1", "1 of 3. Need 2 more.", "One of three. Need two more.")
you("fuses_2", "2 of 3. Need 1 more.", "Two of three. Need one more.")
you("power_1", "Power's back! The console is fully online.", tag="[whispers, relieved]")
you("power_2", "…and that roar. It heard the generators kick in. It's angry now.")
# the power-on cutscene (power_cut.gd): you watch the cage open on the security monitor
you("cut_lock", "No… the cage. That lock is <b>electric</b>.", "No... the cage. That lock is electric.", tag="[whispers, dread rising]")
you("cut_burst", "No. No, no, no—", "No. No, no, no!", tag="[gasps, terrified whisper]")
you("cut_out_1", "It's out. I let it <b>out</b>.", "It's out. I let it out.", tag="[whispers, terrified, voice shaking]")
you("cut_out_2", "It's loose in here. With me.", tag="[whispers, terrified]")
you("door_open", "Green light. The bolt slides back.")
you("radio_call", "I'm trapped inside the Halvorsen Galleria. Everything's locked. There's a lion loose in here. A real lion.",
    tag="[whispers urgently, scared]")
you("safe_1", "Cash bags, a logbook… and a keycard. ROOF ACCESS.", "Cash bags, a logbook... and a keycard. Roof access.")
you("safe_2", "The hatch is at the top of the service ladder, Level 6, east wing.")
you("pump_1", "The pump's running. Pressure's up.")
you("pump_2", "Now the lock.")
you("pump_3", "Up the ladder.")
you("hatch_1", "Hydraulics hiss. The hatch swings open.")
you("hatch_2", "The roof. Go.")
you("pad_lights", "The pad lights come up. He'll see the roof now.")
CHANNELS = [c for c in range(5, 15) if bin(c).count("1") >= 2]
for c in CHANNELS:
    you(f"beacon_next_{c}", f"The beacon next. Channel {c}.")
you("flares_1", "Flares. Real ones.")
you("flares_2", "Onto the pad, and light it.")
you("alarm", "No, no, no — that alarm. It heard that.", "No, no, no... that alarm. It heard that.", tag="[whispers, panicked]")
you("climb_1", "Scratching… on the outside wall. It's climbing.")
you("climb_2", "Lions can climb. Of course lions can climb.", tag="[whispers, terrified]")
you("out_1", "The door — it's <b>out</b>. IT'S OUT.", "The door... it's out. It's OUT.", tag="[panicked whisper]")
you("out_2", "Don't run. Don't run. Get out of its sight. Now.")
you("crash_1", "That crash… metal on stone. The cage.")
you("crash_2", "Oh God. It's out. It's loose in here with me.", tag="[whispers, terrified]")
you("lunge_1", "Jesus— it went for me. Right through the bars.", "Jesus... it went for me. Right through the bars.", tag="[whispers, shaken]")
you("lunge_2", "That door rattled. It won't hold forever. Get away from it.")
you("cage_1", "\"Wild Nights\"… there's a <b>lion</b> in there. A real one.", "Wild Nights... there's a lion in there. A real one.")
you("cage_2", "Look at its ribs. It's starving. And it's staring right at me.")
you("cage_3", "That cage door is barely hanging on its latch. I need to get far away from here.")
you("roar_1", "…What was that?")
you("roar_2", "Thunder? No. That came from <i>inside</i> the building. The atrium.")
you("roar_3", "Again. That's an animal. Something <b>big</b>.")
you("roar_4", "There was a show in the atrium tonight… animals.")
you("retry_late", "Again. Slower this time. Use the dark.")
you("retry", "Not like that. Think. Stay hidden.")
you("loaded", "Where was I… Right. Keep quiet.")
you("wake_1", "…How long was I out?", tag="[groggy, quiet]")
you("wake_2", "The lights are off. Everything's closed. Hello? Anybody?", tag="[uneasy, calling out softly]")
# waking in the top-floor cinema without a flashlight (not generated yet)
you("wake_signal", "Damn, I have no signal…", tag="[frustrated, quiet]")
you("wake_mall", "Wait. The screen, the seats… I'm still in the cinema. I'm still in the <b>mall</b>.", tag="[realizing, uneasy]")
you("wake_dark", "I can't see a thing. My phone's on one percent — no light from that.",
    "I can't see a thing. My phone's on one percent... no light from that.")
you("wake_torch", "There's an outdoor shop right next to the cinema. Flashlights in the window.")
you("torch_smash", "Sorry. Emergency.", tag="[breathless]")
you("torch_got_1", "Light. Thank God.", tag="[relieved, whispering]")
you("torch_got_2", "Batteries don't last forever. Use it when I need it.")
you("nvg_got_1", "Night vision… Now I see it before it sees me.")
you("nvg_got_2", "No light to give me away, either.")
you("doors_sealed", "The main doors would have been sealed anyway. Operations, Level 2 — that's where the controls are.",
    "The main doors would have been sealed anyway. Operations, Level 2... that's where the controls are.")
you("breaker_1", "Main breaker's blown. Three fuse slots, all burnt out.")
# G.fuseFloors: three floors with open stores, not Level 2 (Operations), sorted (main.gd _placePickups)
SHORT = ["B1", "G", "1", "2", "3", "4", "5", "6"]
SAY = {"B1": "B1", "G": "G", "1": "one", "2": "two", "3": "three", "4": "four", "5": "five", "6": "six"}
for combo in itertools.combinations([f for f in range(8) if f != 3], 3):
    names = [SHORT[f] for f in combo]
    you("breaker_floors_" + "_".join(names), "Maintenance log: spare fuse kits left in open stores on floors %s." % ", ".join(names),
        "Maintenance log: spare fuse kits, left in open stores on floors %s, %s and %s." % tuple(SAY[n] for n in names))
you("breaker_3", "The console still has cameras and the PA on battery. That could help.")
you("out_street_1", "Outside. Air. Streetlights.")
you("out_street_2", "And nobody. Not a car moving, not a single person. Where did everyone go?")
you("barricade_1", "Police barricades across every street. Lights going, nobody behind them.")
you("barricade_2", "They've sealed off the whole district… because of it. I'm not walking out of here.")
you("barricade_3", "The helicopter. The roof. That's the only way out.")
you("barricade_4", "I need help from outside. The operations room on Level 2 — security has a radio.",
    "I need help from outside. The operations room on Level 2... security has a radio.")
you("rotors", "I hear it! Rotors!", tag="[breathless, excited whisper]")
you("searchlight", "The searchlight — it's backing off!", "The searchlight... it's backing off!", tag="[breathless whisper]")
you("note_piece", "That's the guard's handwriting. A piece of the safe combination.")
you("note_all", "That's all three pieces. Back to the safe in Operations.")
you("hatch_fault", "The panel says HYDRAULIC FAULT. Even unlocked, the hatch rams have no pressure. The pump panel is right there.",
    "The panel says hydraulic fault. Even unlocked, the hatch rams have no pressure. The pump panel is right there.")
you("card_reader", "A card reader. It wants a security keycard — security keeps those locked up in Operations.",
    "A card reader. It wants a security keycard... security keeps those locked up in Operations.")
you("pad_dead", "Dead. It's on the same circuit as the pad lights. The junction box first.")
you("plaque_hint", "Opening day. Someone might use that for a code.")
LIONS = ["RAJAH", "TAMBO", "AKILI", "KIBWE", "ZURIA", "BAHATI", "JABARI", "SEFU"]  # puzzle_logic.gd LION_NAMES
for n in LIONS:
    c = n.capitalize()
    you(f"poster_name_{n.lower()}", f"{c}. So that's its name.")
    you(f"poster_lion_{n.lower()}", f"{c}… a lion. Here, tonight.")
    you(f"poster_pass_{n.lower()}", f"Tonight's headliner. That's the console password: <b>{n}</b>.",
        f"Tonight's headliner. That's the console password... {c}.")

# out of breath after sprinting (main.gd picks one at random): gasped, not whispered
WINDED = "[out of breath, gasping]"
you("winded_1", "Can't… breathe…", "Can't... breathe...", tag=WINDED)
you("winded_2", "My legs… come on…", "My legs... come on...", tag=WINDED)
you("winded_3", "Need… a second…", "Need... a second...", tag=WINDED)
you("winded_4", "Keep moving… keep moving…", "Keep moving... keep moving...", tag=WINDED)
you("winded_5", "Too slow… it's faster than me…", "Too slow... it's faster than me...", tag=WINDED)

# the door code line changes every game (DDMM): one clip without the digits, found by regex
PATTERNS = [(r"^the day we opened dd mm that s the ops door code [0-9 ]+$", "door_code")]
you("door_code", "", "The day we opened, D D, M M... that's the Ops door code.")

# ---------------------------------------------------------------- the radio (main.gd)
radio("r_goahead", "Emergency services, go ahead.")
radio("r_copy", "…Copy. We had a report from the show organizers. Ground units can't get through the lockdown shutters.")
radio("r_heli", "We're sending a helicopter, but the pilot won't put down on a dark roof.")
for c in CHANNELS:
    radio(f"r_pad_{c}", f"Get the helipad lights on and set the landing beacon to channel {c}. Then fire a flare so he can see you.")
radio("r_hatch", "Your roof hatch is hydraulic, with a keycard lock. Security keeps the keycards in the safe in that room.")
radio("r_move", "And keep moving. Do not let it corner you.", tag="[serious]")
for c in CHANNELS:
    radio(f"r_beacon_{c}", f"Beacon received, channel {c}. We're inbound.")
radio("r_flare", "Fire the flare when you're on the pad. The flares are in the red locker.")
radio("r_seeflare", "We see your flare! ETA a minute and a half. Hold on.", tag="[urgent]")
radio("r_gotyou", "We've got you. Hold on!", voice=PILOT, tag="[shouting over rotor noise]")
radio("r_down", "We're down! Get on the pad, NOW!", voice=PILOT, tag="[shouting over rotor noise]")

# ---------------------------------------------------------------- the PA console (one picked at random)
PA_TEXT = [
    ("pa_closed", "Attention, shoppers. The Halvorsen Galleria is now closed. Please proceed to the nearest exit. Thank you for shopping with us. Good night."),
    ("pa_children", "Attention, please. Lost children may be collected at the information desk on the Ground Floor."),
    ("pa_bags", "This is a security announcement. Please do not leave bags or personal items unattended."),
    ("pa_open", "The Halvorsen Galleria thanks you for your visit. We open again tomorrow at ten a.m."),
    ("pa_doors", "Attention. The doors are now locked. Please remain calm and wait for assistance."),
]


def main():
    items = []; index = {"lines": {}, "patterns": [], "pa": []}
    seen_ids = set()
    for id, group, who, sub, spoken, voice, settings in lines:
        assert id not in seen_ids, id; seen_ids.add(id)
        it = {"id": f"{group}/{id}", "kind": "tts", "voice": voice, "text": spoken}
        if settings: it["settings"] = settings
        items.append(it)
        if sub:
            k = norm(sub)
            assert k not in index["lines"], sub
            index["lines"][k] = f"{group}/{id}"
    for rx, id in PATTERNS: index["patterns"].append({"re": rx, "clip": f"you/{id}"})
    for id, text in PA_TEXT:
        items.append({"id": f"pa/{id}", "kind": "tts", "voice": PA, "settings": FLAT,
                      "text": "[flat, emotionless, prerecorded automated announcement] " + text})
        index["pa"].append(f"pa/{id}")
    spec = {"out_dir": "tools/elevenlabs/raw/voice", "defaults": {"tts": {"model": "eleven_v4"}}, "items": items}
    json.dump(spec, open(os.path.join(ROOT, "tools/elevenlabs/voice.json"), "w"), indent=1)
    out = os.path.join(ROOT, "godot/assets/audio/voice"); os.makedirs(out, exist_ok=True)
    json.dump(index, open(os.path.join(out, "lines.json"), "w"), indent=1, sort_keys=True)
    chars = sum(len(i["text"]) for i in items)
    print(f"{len(items)} clips, {chars} characters (about {chars} credits)")


if __name__ == "__main__":
    main()
