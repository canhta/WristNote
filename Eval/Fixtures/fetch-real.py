#!/usr/bin/env python3
"""Builds the real-speech dev fixtures from CC0 and CC BY corpora (ATTRIBUTION.md).

Each real fixture folder holds a `source.json` saying where its speech comes from, and a
`gold.json` written by hand for everything except `transcript`. This script downloads the
speech, cuts and joins it, writes `audio.m4a` in the Watch Chunk format (AAC, mono, 16 kHz,
~32 kbps) and fills in the gold Note's `transcript` from the corpus's own transcription.

  ami            {"corpus": "ami", "meeting": "IS1009a", "start": 50, "end": 806}
                 AMI Meeting Corpus, individual headset microphones from the Hugging Face
                 copy edinburghcstr/ami (CC BY 4.0), laid on a timeline and mixed. Filler
                 words (uh, um, mm-hmm) are dropped from the transcript.
  fleurs         {"corpus": "fleurs", "config": "vi_vn", "split": "dev", "clips": ["<id>.wav"]}
                 FLEURS (CC BY 4.0), joined with a short pause, `raw_transcription` as the text.
  common-voice   {"corpus": "common-voice", "locale": "vi", "clips": ["common_voice_vi_<n>.mp3"]}
                 Mozilla Common Voice 17.0 (CC0-1.0) from the mirror fsicoli/common_voice_17_0.

Usage: Eval/Fixtures/fetch-real.py [fixture ...]   (needs ffmpeg, afconvert; python 3 standard library only)
Downloads are cached in $TMPDIR/wristnote-real.
"""
import array
import csv
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
DEV = os.path.join(HERE, "dev")
CACHE = os.path.join(tempfile.gettempdir(), "wristnote-real")
RATE = 16000
FILLERS = {"uh", "um", "mm", "hmm", "mm-hmm", "uh-huh", "erm", "er", "eh", "huh"}
HF = "https://huggingface.co/datasets"


def fetch(url, name):
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, name)
    if not os.path.exists(path):
        urllib.request.urlretrieve(url, path)
    return path


def to_wav(source, out):
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", source, "-ac", "1", "-ar", str(RATE), out], check=True)


def encode(wav_path, folder):
    levelled = wav_path + ".levelled.wav"
    subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-y", "-i", wav_path, "-af", "loudnorm=I=-23:TP=-2:LRA=11", "-ac", "1", "-ar", str(RATE), levelled],
        check=True,
    )
    subprocess.run(
        ["afconvert", "-f", "m4af", "-d", "aac@16000", "-c", "1", "-b", "32000", levelled, os.path.join(folder, "audio.m4a")],
        check=True,
    )


def dump(gold):
    """gold.json as the repository writes it: one line per object in a list."""
    compact = lambda value: json.dumps(value, ensure_ascii=False, separators=(", ", ": "))
    lines = []
    for index, (key, value) in enumerate(gold.items()):
        comma = "," if index < len(gold) - 1 else ""
        if isinstance(value, list) and value and isinstance(value[0], dict):
            lines.append(f'  "{key}": [')
            lines += [f"    {compact(item)}" + ("," if n < len(value) - 1 else "") for n, item in enumerate(value)]
            lines.append("  ]" + comma)
        else:
            lines.append(f'  "{key}": {compact(value)}{comma}')
    return "{\n" + "\n".join(lines) + "\n}\n"


def sentence_case(text):
    return text[:1].upper() + text[1:]


def ami_rows(meeting):
    rows, offset = [], 0
    while True:
        query = urllib.parse.urlencode(
            {"dataset": "edinburghcstr/ami", "config": "ihm", "split": "test",
             "where": f"\"meeting_id\"='{meeting}'", "offset": offset, "length": 100}
        )
        for attempt in range(5):
            try:
                page = json.load(urllib.request.urlopen("https://datasets-server.huggingface.co/filter?" + query, timeout=120))
                break
            except urllib.error.URLError:
                if attempt == 4:
                    raise
                time.sleep(5)
        rows += [r["row"] for r in page["rows"]]
        offset += len(page["rows"])
        if not page["rows"] or offset >= page["num_rows_total"]:
            return sorted(rows, key=lambda r: r["begin_time"])


def build_ami(spec, folder, work):
    start, end = spec["start"], spec["end"]
    rows = [r for r in ami_rows(spec["meeting"]) if r["begin_time"] >= start and r["end_time"] <= end]
    mix = array.array("h", bytes(2 * int((end - start) * RATE)))
    transcript = []
    for row in rows:
        clip = fetch(row["audio"][0]["src"], f"ami-{row['audio_id']}.wav")
        pcm = subprocess.run(
            ["ffmpeg", "-loglevel", "error", "-i", clip, "-f", "s16le", "-ac", "1", "-ar", str(RATE), "-"],
            check=True, capture_output=True,
        ).stdout
        samples = array.array("h", pcm)
        offset = int((row["begin_time"] - start) * RATE)
        for i, s in enumerate(samples):
            if offset + i >= len(mix):
                break
            mix[offset + i] = max(-32768, min(32767, mix[offset + i] + s))
        words = [t for t in row["text"].lower().split() if t not in FILLERS]
        if words:
            transcript.append({"language": "en", "text": sentence_case(" ".join(words))})
    path = os.path.join(work, "mix.wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(mix.tobytes())
    return path, transcript


def join(clips, work):
    pause = os.path.join(work, "pause.wav")
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "lavfi", "-i", f"anullsrc=r={RATE}:cl=mono", "-t", "0.6", pause], check=True)
    listing = os.path.join(work, "list.txt")
    with open(listing, "w") as f:
        for n, clip in enumerate(clips):
            wav = os.path.join(work, f"clip{n}.wav")
            to_wav(clip, wav)
            f.write(f"file '{wav}'\nfile '{pause}'\n")
    out = os.path.join(work, "joined.wav")
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "concat", "-safe", "0", "-i", listing, "-ac", "1", "-ar", str(RATE), out], check=True)
    return out


def build_fleurs(spec, folder, work):
    config, split = spec["config"], spec["split"]
    archive = fetch(f"{HF}/google/fleurs/resolve/main/data/{config}/audio/{split}.tar.gz", f"fleurs-{config}-{split}.tar.gz")
    table = fetch(f"{HF}/google/fleurs/resolve/main/data/{config}/{split}.tsv", f"fleurs-{config}-{split}.tsv")
    text = {}
    for row in csv.reader(open(table, encoding="utf-8"), delimiter="\t", quoting=csv.QUOTE_NONE):
        text.setdefault(row[1], row[2])
    members = [f"{split}/{c}" for c in spec["clips"]]
    subprocess.run(["tar", "xzf", archive, "-C", work] + members, check=True)
    language = "vi" if config.startswith("vi") else "en"
    transcript = [{"language": language, "text": text[c]} for c in spec["clips"]]
    return join([os.path.join(work, m) for m in members], work), transcript


def build_common_voice(spec, folder, work):
    locale = spec["locale"]
    archive = fetch(f"{HF}/fsicoli/common_voice_17_0/resolve/main/audio/{locale}/test/{locale}_test_0.tar", f"cv-{locale}-test.tar")
    table = fetch(f"{HF}/fsicoli/common_voice_17_0/resolve/main/transcript/{locale}/test.tsv", f"cv-{locale}-test.tsv")
    text = {}
    for row in csv.DictReader(open(table, encoding="utf-8"), delimiter="\t", quoting=csv.QUOTE_NONE):
        text[row["path"]] = row["sentence"]
    members = [f"{locale}_test_0/{c}" for c in spec["clips"]]
    subprocess.run(["tar", "xf", archive, "-C", work] + members, check=True)
    transcript = [{"language": locale, "text": text[c]} for c in spec["clips"]]
    return join([os.path.join(work, m) for m in members], work), transcript


BUILDERS = {"ami": build_ami, "fleurs": build_fleurs, "common-voice": build_common_voice}


def main(only):
    for name in sorted(os.listdir(DEV)):
        folder = os.path.join(DEV, name)
        source = os.path.join(folder, "source.json")
        if not os.path.exists(source) or (only and name not in only):
            continue
        spec = json.load(open(source))
        with tempfile.TemporaryDirectory() as work:
            wav, transcript = BUILDERS[spec["corpus"]](spec, folder, work)
            encode(wav, folder)
        gold_path = os.path.join(folder, "gold.json")
        gold = json.load(open(gold_path))
        gold["transcript"] = transcript
        with open(gold_path, "w") as f:
            f.write(dump(gold))
        print(f"{name}: {len(transcript)} lines")


if __name__ == "__main__":
    main(set(sys.argv[1:]))
