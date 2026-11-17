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


if __name__ == "__main__":
    for step in sys.argv[1:] or ["voice", "music", "lion"]:
        {"voice": voice, "music": music, "lion": lion}[step]()
