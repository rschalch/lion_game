#!/usr/bin/env python3
"""Generate game audio with ElevenLabs, once, into files the game ships with.

Nothing here runs during play: the game only plays the MP3s this writes. Re-running skips every
file that already exists, so credits are only spent on new or deleted entries.

    ELEVENLABS_API_KEY=... python3 tools/elevenlabs/gen.py tools/elevenlabs/voice.json [--only id,id] [--force]

A spec file is JSON: {"out_dir": "...", "defaults": {...}, "items": [...]}. Each item has an "id"
and a "kind":
  - "tts":   text, voice, model (default eleven_v4), settings (voice_settings)
  - "music": prompt or composition_plan, length_ms, model (default music_v2_5)
  - "sfx":   text, duration (seconds), prompt_influence
The output is <out_dir>/<id>.mp3. Paths in the spec are relative to the repository root.
Python standard library only. The key is read from the environment and only sent in a header.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
API = "https://api.elevenlabs.io"


def post(path, body, key, timeout=600):
    req = urllib.request.Request(API + path, data=json.dumps(body).encode(), method="POST",
                                 headers={"xi-api-key": key, "Content-Type": "application/json",
                                          "Accept": "audio/mpeg"})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except urllib.error.HTTPError as e:
            msg = e.read().decode("utf-8", "replace")[:500]
            if e.code in (429, 500, 502, 503) and attempt < 3:
                time.sleep(5 * (attempt + 1)); continue
            raise SystemExit(f"HTTP {e.code} on {path}: {msg}")
        except (urllib.error.URLError, TimeoutError) as e:
            if attempt < 3:
                time.sleep(5 * (attempt + 1)); continue
            raise SystemExit(f"network error on {path}: {e}")


def credits(key):
    req = urllib.request.Request(API + "/v1/user/subscription", headers={"xi-api-key": key})
    with urllib.request.urlopen(req, timeout=30) as r:
        d = json.load(r)
    return d["character_count"], d["character_limit"]


def request_for(it):
    kind = it["kind"]
    if kind == "tts":
        body = {"text": it["text"], "model_id": it.get("model", "eleven_v4")}
        if "settings" in it: body["voice_settings"] = it["settings"]
        if "seed" in it: body["seed"] = it["seed"]
        return f"/v1/text-to-speech/{it['voice']}?output_format=mp3_44100_128", body
    if kind == "music":
        body = {"model_id": it.get("model", "music_v2_5")}
        if "composition_plan" in it:
            body["composition_plan"] = it["composition_plan"]
        else:
            body["prompt"] = it["prompt"]
            body["music_length_ms"] = it["length_ms"]
            body["force_instrumental"] = it.get("instrumental", True)
        return "/v1/music?output_format=mp3_44100_192", body
    if kind == "sfx":
        body = {"text": it["text"], "prompt_influence": it.get("prompt_influence", 0.5)}
        if "duration" in it: body["duration_seconds"] = it["duration"]
        if it.get("loop"): body["loop"] = True
        return "/v1/sound-generation?output_format=mp3_44100_128", body
    raise SystemExit(f"unknown kind {kind!r} in {it['id']}")


def main():
    args = sys.argv[1:]
    if not args: raise SystemExit(__doc__)
    spec_path = args[0]
    only = None; force = "--force" in args
    if "--only" in args: only = set(args[args.index("--only") + 1].split(","))
    key = os.environ.get("ELEVENLABS_API_KEY", "").strip()
    if not key: raise SystemExit("set ELEVENLABS_API_KEY")
    spec = json.load(open(spec_path))
    out_dir = os.path.join(ROOT, spec["out_dir"]); os.makedirs(out_dir, exist_ok=True)
    defaults = spec.get("defaults", {})
    used0, limit = credits(key)
    made = 0
    for raw in spec["items"]:
        it = {**defaults.get(raw["kind"], {}), **raw}
        if only and it["id"] not in only: continue
        out = os.path.join(out_dir, it["id"] + ".mp3")
        if os.path.exists(out) and not force: continue
        path, body = request_for(it)
        print(f"-> {it['id']} ({it['kind']})", flush=True)
        data = post(path, body, key)
        os.makedirs(os.path.dirname(out), exist_ok=True)
        tmp = out + ".part"
        with open(tmp, "wb") as f: f.write(data)
        os.replace(tmp, out)
        made += 1
    used1, _ = credits(key)
    print(f"made {made} file(s); credits used this run: {used1 - used0}; total {used1}/{limit}")


if __name__ == "__main__":
    main()
