#!/usr/bin/env python3
"""Turn the raw ElevenLabs downloads (tools/elevenlabs/raw/, not in git) into the files the Godot
game ships (godot/assets/audio/). Free to re-run: it only uses ffmpeg, no credits.

    python3 tools/elevenlabs/post.py [voice] [music] [lion]

voice  you/*   the player, whispered: loudness-normalized, dry (the game plays them in your head)
       radio/* band-limited, compressed and a little crunchy, like a handheld radio
       pa/*    ceiling-speaker EQ; the hall echo comes from the game's reverb send
music  dread, tension, stalk and chase are made to loop seamlessly (the tail is crossfaded into
       the head) and matched to the loudness of the tracks they replace, so music.gd's LEVEL
       mix still holds; the stingers and the title, win and death themes are normalized
lion   the AI growls that passed the audition, prepared like the real clips (mono, -1 dBFS peak)
yell   your shouts (audition/shout, all nine passed): louder than the whispers (-13 LUFS), dry,
       named by the moment they fit (main.gd yell): scared_*, confront_*, calm_*
fall   your voice in a bad fall (audition/fall, fall_audition.json): fear_* screams as you drop,
       pain_* cries when you land hurt, crawl_* groans while you crawl (main.gd _fallVoice)
"""
import os
import subprocess
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RAW = os.path.join(ROOT, "tools/elevenlabs/raw")
OUT = os.path.join(ROOT, "godot/assets/audio")

VOICE_FX = {
    "you": "highpass=f=80,loudnorm=I=-17:TP=-1.5:LRA=11",
    "radio": "highpass=f=320,lowpass=f=3400,acompressor=threshold=-22dB:ratio=6:attack=5:release=80,"
             "volume=4,asoftclip=type=tanh,volume=0.5,loudnorm=I=-18:TP=-1.5:LRA=7",
    "pa": "highpass=f=260,lowpass=f=5500,equalizer=f=2200:t=q:w=1.2:g=4,acompressor=threshold=-20dB:ratio=4,"
          "loudnorm=I=-18:TP=-1.5:LRA=7",
}
# loudness (LUFS) of the Kevin MacLeod tracks these replace, measured with ffmpeg ebur128
LOOPS = {"dread": -27.3, "tension": -27.3, "stalk": -12.1, "chase": -8.3}
ONESHOTS = {"sting": -15.1, "sting_good": -18.0, "title": -16.0, "win": -16.0, "death": -16.0}
XFADE = 4.0
LION = {"ai_growl_hunt": "growl_hunt", "ai_growl_long": "growl_long"}  # out name -> audition clip
# out name -> audition clip (tools/elevenlabs/audition/shout, from shout_audition.json)
YELL = {"scared_1": "6_chris_hey_scared", "scared_2": "3_chris_ahh", "scared_3": "4_chris_haah", "scared_4": "7_sfx_hey",
        "confront_1": "2_chris_hey_hey", "confront_2": "8_sfx_yell", "confront_3": "9_sfx_hey_hey",
        "calm_1": "1_chris_hey", "calm_2": "5_chris_oi"}

# out name (assets/audio/voice/fall) -> audition clip (tools/elevenlabs/audition/fall), loudness
FALL = {"fear_1": ("fear_1_chris_scream", -13), "fear_2": ("fear_2_chris_no", -13), "fear_3": ("fear_3_chris_gasp", -13),
        "fear_4": ("fear_4_sfx_scream", -13),
        "pain_1": ("pain_1_chris_agony", -14), "pain_2": ("pain_2_chris_leg", -14), "pain_3": ("pain_3_chris_teeth", -14),
        "pain_4": ("pain_4_sfx_cry", -14),
        "crawl_1": ("crawl_1_chris_whimper", -20), "crawl_2": ("crawl_2_chris_comeon", -20),
        "crawl_3": ("crawl_3_chris_breath", -20), "crawl_4": ("crawl_4_chris_hurts", -20)}


def ff(*args):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *args], check=True)


def dur(path):
    return float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path],
                                capture_output=True, text=True, check=True).stdout)


def lufs_of(path):
    err = subprocess.run(["ffmpeg", "-nostats", "-i", path, "-af", "ebur128", "-f", "null", "-"],
                         capture_output=True, text=True).stderr
    return float([l for l in err.splitlines() if l.strip().startswith("I:")][-1].split()[1])


def match(path, target):
    """loudnorm misses its target on very dynamic music; finish with a measured gain + limiter."""
    gain = target - lufs_of(path)
    if abs(gain) < 0.3: return
    tmp = path + ".tmp.mp3"
    ff("-i", path, "-af", f"volume={gain:.2f}dB,alimiter=limit=0.93:level=false", "-b:a", "160k", tmp)
    os.replace(tmp, path)


def voice():
    n = 0
    for group, fx in VOICE_FX.items():
        src_dir = os.path.join(RAW, "voice", group); dst_dir = os.path.join(OUT, "voice", group)
        os.makedirs(dst_dir, exist_ok=True)
        for f in sorted(os.listdir(src_dir)):
            if not f.endswith(".mp3"): continue
            ff("-i", os.path.join(src_dir, f), "-af", fx, "-ac", "1", "-ar", "44100", "-b:a", "96k", os.path.join(dst_dir, f))
            n += 1
    print(f"voice: {n} clips")


def music():
    dst = os.path.join(OUT, "music")
    for name, lufs in LOOPS.items():
        src = os.path.join(RAW, "music", name + ".mp3"); L = dur(src)
        # out = head..tail with the last XFADE s crossfaded into the first XFADE s: it starts at
        # XFADE and ends exactly there again, so the loop point is seamless
        ff("-i", src, "-i", src, "-filter_complex",
           f"[0:a]atrim={XFADE}:{L},asetpts=PTS-STARTPTS[a];[1:a]atrim=0:{XFADE},asetpts=PTS-STARTPTS[b];"
           f"[a][b]acrossfade=d={XFADE}:c1=qsin:c2=qsin,loudnorm=I={lufs}:TP=-1:LRA=20",
           "-ar", "44100", "-b:a", "160k", os.path.join(dst, name + ".mp3"))
        match(os.path.join(dst, name + ".mp3"), lufs)
    for name, lufs in ONESHOTS.items():
        ff("-i", os.path.join(RAW, "music", name + ".mp3"), "-af", f"loudnorm=I={lufs}:TP=-1:LRA=20",
           "-ar", "44100", "-b:a", "160k", os.path.join(dst, name + ".mp3"))
        match(os.path.join(dst, name + ".mp3"), lufs)
    print("music: " + ", ".join([*LOOPS, *ONESHOTS]))


def lion():
    for out, src in LION.items():
        ff("-i", os.path.join(ROOT, "tools/elevenlabs/audition/lion", src + ".mp3"), "-af",
           "afade=t=in:d=0.02,areverse,afade=t=in:d=0.08,areverse,loudnorm=I=-16:TP=-1",
           "-ac", "1", "-b:a", "128k", os.path.join(OUT, "lion", out + ".mp3"))
    print("lion: " + ", ".join(LION))


def yell():
    os.makedirs(os.path.join(OUT, "voice/yell"), exist_ok=True)
    for out, src in YELL.items():
        ff("-i", os.path.join(ROOT, "tools/elevenlabs/audition/shout", src + ".mp3"), "-af",
           "highpass=f=80,afade=t=in:d=0.01,areverse,afade=t=in:d=0.06,areverse,loudnorm=I=-13:TP=-1",
           "-ac", "1", "-b:a", "128k", os.path.join(OUT, "voice/yell", out + ".mp3"))
    print("yell: " + ", ".join(YELL))


def fall():
    os.makedirs(os.path.join(OUT, "voice/fall"), exist_ok=True)
    for out, (src, lufs) in FALL.items():
        ff("-i", os.path.join(ROOT, "tools/elevenlabs/audition/fall", src + ".mp3"), "-af",
           f"highpass=f=80,afade=t=in:d=0.01,areverse,afade=t=in:d=0.08,areverse,loudnorm=I={lufs}:TP=-1",
           "-ac", "1", "-b:a", "128k", os.path.join(OUT, "voice/fall", out + ".mp3"))
    print("fall: " + ", ".join(FALL))


SFX = os.path.join(ROOT, "tools/elevenlabs/audition/sfx")
# out name (assets/audio/weather) -> audition clip, loudness
STORM_LOOPS = {"rain_in": ("rain_inside_2", -22.0), "rain_out": ("rain_outside", -18.0)}
# thunder: the second round (audition/thunder, thunder_audition.json), deep booms and rolls; the
# first round's close claps were mostly crackle and sounded like a spark
THUNDER = {"thunder_far_0": ("far_1", -16.0), "thunder_far_1": ("far_2", -16.0), "thunder_far_2": ("far_3", -16.0),
           "thunder_close_0": ("close_1", -11.0), "thunder_close_1": ("close_2", -11.0), "thunder_close_2": ("close_3", -11.0)}
STORM_HITS = {"glass_0": ("glass_1", -11.0), "glass_1": ("glass_2", -11.0), "glass_2": ("glass_3", -11.0),
              "glass_small": ("glass_small", -13.0)}
RAIN_XFADE = 2.5


def storm():
    """The rainy night: rain loops (crossfaded tail into head, seamless), thunder and glass."""
    dst = os.path.join(OUT, "weather")
    os.makedirs(dst, exist_ok=True)
    for out, (src, lufs) in STORM_LOOPS.items():
        p = os.path.join(SFX, src + ".mp3"); L = dur(p)
        ff("-i", p, "-i", p, "-filter_complex",
           f"[0:a]atrim={RAIN_XFADE}:{L},asetpts=PTS-STARTPTS[a];[1:a]atrim=0:{RAIN_XFADE},asetpts=PTS-STARTPTS[b];"
           f"[a][b]acrossfade=d={RAIN_XFADE}:c1=qsin:c2=qsin,loudnorm=I={lufs}:TP=-2:LRA=11",
           "-ar", "44100", "-b:a", "160k", os.path.join(dst, out + ".mp3"))
        match(os.path.join(dst, out + ".mp3"), lufs)
    for out, (src, lufs) in STORM_HITS.items():
        # thunder and glass start at once, on the flash or the hit: the clip's quiet lead-in is cut
        ff("-i", os.path.join(SFX, src + ".mp3"), "-af",
           "silenceremove=start_periods=1:start_threshold=-30dB:start_silence=0.02,"
           f"afade=t=in:d=0.005,areverse,afade=t=in:d=0.3,areverse,loudnorm=I={lufs}:TP=-1:LRA=20",
           "-ar", "44100", "-b:a", "160k", os.path.join(dst, out + ".mp3"))
        match(os.path.join(dst, out + ".mp3"), lufs)
    for out, (src, lufs) in THUNDER.items():
        # weight in the lows, no fizz on top: a boom you feel, not a crack
        ff("-i", os.path.join(ROOT, "tools/elevenlabs/audition/thunder", src + ".mp3"), "-af",
           "lowpass=f=5000,bass=g=4:f=90,afade=t=in:d=0.005,areverse,afade=t=in:d=0.6,areverse,"
           f"loudnorm=I={lufs}:TP=-1:LRA=20", "-ar", "44100", "-b:a", "160k", os.path.join(dst, out + ".mp3"))
        match(os.path.join(dst, out + ".mp3"), lufs)
    print("storm: " + ", ".join([*STORM_LOOPS, *STORM_HITS, *THUNDER]))


# step set (assets/audio/steps/<set>/N.mp3) -> audition clip, shortest gap between steps (s)
STEPS = {"tile": ("steps_tile_walk", 0.3), "tile_run": ("steps_tile_run", 0.18), "tile_sneak": ("steps_tile_sneak", 0.35),
         "store": ("steps_store_walk", 0.3), "metal": ("steps_metal_walk", 0.3)}
SR = 44100


def _pcm(path):
    import array
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "s16le", "-"],
                         capture_output=True, check=True).stdout
    a = array.array("h"); a.frombytes(raw)
    return a


def _onsets(a, gap):
    """Footfalls: where the 10 ms loudness jumps well above the quiet between steps."""
    hop = SR // 100
    env = [max(abs(x) for x in a[i:i + hop]) for i in range(0, len(a) - hop, hop)]
    top = max(env)
    floor_ = sorted(env)[len(env) // 4]
    thr = floor_ + (top - floor_) * 0.18
    out, last = [], -10.0
    for i in range(1, len(env)):
        t = i / 100
        if env[i] > thr and env[i - 1] <= thr and t - last >= gap:
            out.append(t); last = t
    return out


def steps():
    """Slice the ElevenLabs walking clips into single footsteps, one file each, levelled like the
    recordings they replace (peak -2.5 dBFS). The roof's gravel steps stay the real recordings."""
    for name, (src, gap) in STEPS.items():
        path = os.path.join(SFX, src + ".mp3")
        a = _pcm(path); L = len(a) / SR
        ons = _onsets(a, gap)
        dst = os.path.join(OUT, "steps", name)
        os.makedirs(dst, exist_ok=True)
        for f in os.listdir(dst):
            if f.endswith(".mp3") or f.endswith(".mp3.import"): os.remove(os.path.join(dst, f))
        n = 0
        for i, t in enumerate(ons):
            t0 = max(0.0, t - 0.015)
            t1 = min(L, (ons[i + 1] - 0.02) if i + 1 < len(ons) else t + 0.45, t + 0.45)
            if t1 - t0 < 0.08: continue
            d = t1 - t0
            ff("-i", path, "-af", f"atrim={t0:.3f}:{t1:.3f},asetpts=PTS-STARTPTS,afade=t=in:d=0.004,"
               f"afade=t=out:st={max(0.0, d - 0.08):.3f}:d=0.08,highpass=f=60",
               "-ac", "1", "-ar", "44100", os.path.join(dst, f"{n}.tmp.mp3"))
            peak = float([l for l in subprocess.run(["ffmpeg", "-nostats", "-i", os.path.join(dst, f"{n}.tmp.mp3"), "-af",
                          "astats=metadata=0", "-f", "null", "-"], capture_output=True, text=True).stderr.splitlines()
                          if "Peak level dB" in l][-1].split()[-1])
            ff("-i", os.path.join(dst, f"{n}.tmp.mp3"), "-af", f"volume={-2.5 - peak:.2f}dB", "-b:a", "128k",
               os.path.join(dst, f"{n}.mp3"))
            os.remove(os.path.join(dst, f"{n}.tmp.mp3"))
            n += 1
        print(f"steps {name}: {n} footfalls from {src}")


UI = {"hover": "ui_hover", "select": "ui_select", "back": "ui_back", "pickup": "ui_pickup", "objective": "ui_objective",
      "keypad": "ui_keypad", "success": "ui_success", "fail": "ui_fail", "map": "ui_map"}


def ui():
    """Menu and interface sounds: trimmed of leading silence, levelled (-16 LUFS), dry."""
    dst = os.path.join(OUT, "ui")
    os.makedirs(dst, exist_ok=True)
    for out, src in UI.items():
        ff("-i", os.path.join(SFX, src + ".mp3"), "-af",
           "silenceremove=start_periods=1:start_threshold=-50dB,afade=t=in:d=0.003,areverse,"
           "silenceremove=start_periods=1:start_threshold=-55dB,afade=t=in:d=0.05,areverse,loudnorm=I=-16:TP=-1:LRA=11",
           "-ac", "1", "-ar", "44100", "-b:a", "128k", os.path.join(dst, out + ".mp3"))
    print("ui: " + ", ".join(UI))


if __name__ == "__main__":
    for step in sys.argv[1:] or ["voice", "music", "lion", "yell", "fall", "storm", "steps", "ui"]:
        {"voice": voice, "music": music, "lion": lion, "yell": yell, "fall": fall, "storm": storm, "steps": steps, "ui": ui}[step]()
