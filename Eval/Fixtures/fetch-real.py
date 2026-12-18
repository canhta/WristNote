#!/usr/bin/env python3
"""Builds the real-speech fixtures, dev and golden, from CC0 and CC BY corpora (ATTRIBUTION.md).

Each real fixture folder holds a `source.json` saying where its speech comes from, and a
`gold.json` written by hand for everything except `transcript`. This script downloads the
speech from a host that permits downloading (never from YouTube), cuts and joins it, writes
`audio.m4a` in the Watch Chunk format (AAC, mono, 16 kHz, ~32 kbps) and fills in the gold
Note's `transcript` from the source's own human transcription.

  ami            {"corpus": "ami", "meeting": "IS1009a", "start": 50, "end": 806,
                  "split": "test", "speaker": "<id>"}
                 AMI Meeting Corpus, individual headset microphones from the Hugging Face
                 copy edinburghcstr/ami (CC BY 4.0), laid on a timeline and mixed. "split"
                 is the copy's split holding the meeting (default "test"). With "speaker",
                 only that participant's utterances are kept: their own headset, silent
                 between them, and only their lines in the transcript. Filler words (uh,
                 um, mm-hmm) are dropped from the transcript.
  fleurs         {"corpus": "fleurs", "config": "vi_vn", "split": "dev", "clips": ["<id>.wav"]}
                 FLEURS (CC BY 4.0), joined with a short pause, `raw_transcription` as the text.
  common-voice   {"corpus": "common-voice", "locale": "vi", "clips": ["common_voice_vi_<n>.mp3"]}
                 Mozilla Common Voice 17.0 (CC0-1.0) from the mirror fsicoli/common_voice_17_0.
  icsi           {"corpus": "icsi", "meeting": "Bed006", "start": 3085, "end": 3740, "microphone": <m>}
                 ICSI Meeting Corpus (CC BY 4.0) from groups.inf.ed.ac.uk, with its MRT
                 transcripts. <m> is "headset-mix" (every close-talking channel mixed),
                 a desktop channel such as "chanE" (one PZM on the table: far-mic), or
                 "speaker:<id>" (that participant's own headset, silent outside their
                 segments, and only their lines in the transcript). Lines that fall wholly
                 inside the window are kept; digit-reading segments, fillers and
                 annotations are dropped.
  yodas          {"corpus": "yodas", "shard": "vi000", "file": "00000131", "audio_id": "<id>",
                  "start": 0, "end": 120}
                 YODAS2 (espnet/yodas2.1, CC BY 4.0; CC BY YouTube videos with the subtitles
                 their channel uploaded). Caption segments that fall wholly inside the
                 window are the transcript, without the speaker labels and glosses in
                 brackets the captioner added. The audio shard is large (~1.4 GB).

Usage: Eval/Fixtures/fetch-real.py [fixture ...]   (needs ffmpeg, afconvert; python 3 standard library only)
Downloads are cached in $TMPDIR/wristnote-real.
"""
import array
import csv
import html
import json
import os
import re
import struct
import subprocess
import sys
import tarfile
import tempfile
import time
import urllib.parse
import urllib.request
import wave
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
SETS = [os.path.join(HERE, "dev"), os.path.join(HERE, "golden")]
CACHE = os.path.join(tempfile.gettempdir(), "wristnote-real")
RATE = 16000
FILLERS = {"uh", "um", "mm", "hmm", "mm-hmm", "uh-huh", "erm", "er", "eh", "huh"}
HF = "https://huggingface.co/datasets"


def retrying(attempt_download):
    """Calls `attempt_download` up to five times: the hosts sometimes stall or time out."""
    for attempt in range(5):
        try:
            return attempt_download()
        except OSError:
            if attempt == 4:
                raise
            time.sleep(5)


def fetch(url, name):
    """The file at `url`, cached as `name`; a download lands in the cache only when complete."""
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, name)
    if not os.path.exists(path):
        def download():
            partial = path + ".partial"
            with urllib.request.urlopen(url, timeout=120) as response, open(partial, "wb") as out:
                while chunk := response.read(1 << 20):
                    out.write(chunk)
            os.replace(partial, path)
        retrying(download)
    return path


def to_wav(source, out):
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", source, "-ac", "1", "-ar", str(RATE), out], check=True)


def zero_header_times(path):
    """afconvert stamps the encode time into the mvhd, tkhd and mdhd boxes; zero them so a rebuild is byte-identical."""
    with open(path, "r+b") as f:
        data = bytearray(f.read())

        def walk(start, end):
            while start + 8 <= end:
                size, kind = struct.unpack(">I4s", data[start : start + 8])
                if kind in (b"moov", b"trak", b"mdia"):
                    walk(start + 8, start + size)
                elif kind in (b"mvhd", b"tkhd", b"mdhd"):
                    width = 8 if data[start + 8] == 1 else 4
                    data[start + 12 : start + 12 + 2 * width] = bytes(2 * width)
                start += size

        walk(0, len(data))
        f.seek(0)
        f.write(data)


def encode(wav_path, folder):
    levelled = wav_path + ".levelled.wav"
    audio = os.path.join(folder, "audio.m4a")
    subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-y", "-i", wav_path, "-af", "loudnorm=I=-23:TP=-2:LRA=11", "-ac", "1", "-ar", str(RATE), levelled],
        check=True,
    )
    subprocess.run(
        ["afconvert", "-f", "m4af", "-d", "aac@16000", "-c", "1", "-b", "32000", levelled, audio],
        check=True,
    )
    zero_header_times(audio)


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


def ami_rows(meeting, split):
    rows, offset = [], 0
    while True:
        query = urllib.parse.urlencode(
            {"dataset": "edinburghcstr/ami", "config": "ihm", "split": split,
             "where": f"\"meeting_id\"='{meeting}'", "offset": offset, "length": 100}
        )
        page = retrying(lambda: json.load(urllib.request.urlopen("https://datasets-server.huggingface.co/filter?" + query, timeout=120)))
        rows += [r["row"] for r in page["rows"]]
        offset += len(page["rows"])
        if not page["rows"] or offset >= page["num_rows_total"]:
            return sorted(rows, key=lambda r: r["begin_time"])


def build_ami(spec, folder, work):
    start, end = spec["start"], spec["end"]
    rows = [r for r in ami_rows(spec["meeting"], spec.get("split", "test")) if r["begin_time"] >= start and r["end_time"] <= end]
    if "speaker" in spec:
        rows = [r for r in rows if r["speaker_id"] == spec["speaker"]]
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


ICSI = "https://groups.inf.ed.ac.uk/ami"


def icsi_meeting(meeting):
    """The meeting's segments as (start, end, participant, text), and its participants' channels."""
    archive = fetch(f"{ICSI}/ICSICorpusAnnotations/ICSI_original_transcripts.zip", "icsi-transcripts.zip")
    with zipfile.ZipFile(archive) as z:
        mrt = z.read(f"transcripts/{meeting}.mrt").decode("iso-8859-1")
    channels = dict(re.findall(r'<Participant Name="(\w+)" Channel="(\w+)"', mrt))
    segments = []
    for match in re.finditer(r"<Segment ([^>]*)>(.*?)</Segment>", mrt, re.S):
        attributes = dict(re.findall(r'(\w+)="([^"]*)"', match.group(1)))
        if attributes.get("DigitTask") == "true" or "Participant" not in attributes:
            continue
        text = icsi_text(match.group(2))
        if text:
            segments.append((float(attributes["StartTime"]), float(attributes["EndTime"]), attributes["Participant"], text))
    return segments, channels


def icsi_text(raw):
    """A segment's words: annotations dropped, spelled letters joined (O_ K → OK), no fillers."""
    text = re.sub(r"<(VocalSound|Comment|NonVocalSound|Pause)[^>]*/>", " ", raw)
    text = re.sub(r"</?(Emphasis|Uncertain|Pronounce|Foreign)[^>]*>", " ", text)
    text = html.unescape(text.replace("@@", " "))
    text = re.sub(r"(?:(?<![A-Za-z])[A-Za-z]_\s*)+[A-Za-z](?![A-Za-z])", lambda m: re.sub(r"[_\s]", "", m.group(0)), text).replace("_", "")
    words = [w for w in text.split() if w.lower().strip(",.?!") not in FILLERS and w not in ("-", "--")]
    return " ".join(words)


def icsi_channel(meeting, channel, work):
    """One channel of the original release (shorten-compressed SPHERE) as 16 kHz WAV."""
    sphere = fetch(f"{ICSI}/ICSIsignals/SPH/{meeting}/{channel}.sph", f"icsi-{meeting}-{channel}.sph")
    out = os.path.join(work, f"{channel}.wav")
    to_wav(sphere, out)
    return out


def build_icsi(spec, folder, work):
    meeting, start, end, microphone = spec["meeting"], spec["start"], spec["end"], spec["microphone"]
    segments, channels = icsi_meeting(meeting)
    inside = [s for s in segments if s[0] >= start and s[1] <= end]
    cut = os.path.join(work, "cut.wav")
    if microphone == "headset-mix":
        source = fetch(f"{ICSI}/ICSIsignals/NXT/{meeting}.interaction.wav", f"icsi-{meeting}-mix.wav")
    elif microphone.startswith("speaker:"):
        speaker = microphone.split(":", 1)[1]
        inside = [s for s in inside if s[2] == speaker]
        source = icsi_channel(meeting, channels[speaker], work)
    else:
        source = icsi_channel(meeting, microphone, work)
    subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-y", "-i", source, "-ss", str(start), "-to", str(end), "-ac", "1", "-ar", str(RATE), cut],
        check=True,
    )
    if microphone.startswith("speaker:"):
        with wave.open(cut, "rb") as w:
            samples = array.array("h", w.readframes(w.getnframes()))
        keep = array.array("h", bytes(2 * len(samples)))
        for s, e, _, _ in inside:
            a, b = max(0, int((s - start - 0.1) * RATE)), min(len(samples), int((e - start + 0.1) * RATE))
            keep[a:b] = samples[a:b]
        with wave.open(cut, "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(keep.tobytes())
    return cut, [{"language": "en", "text": text} for _, _, _, text in inside]


VIETNAMESE = re.compile(r"[ăâđêôơưàảãáạằẳẵắặầẩẫấậèẻẽéẹềểễếệìỉĩíịòỏõóọồổỗốộờởỡớợùủũúụừửữứựỳỷỹýỵ]", re.I)


def yodas_text(raw):
    """A caption's words: no list dash or speaker label, no glosses in brackets, no ellipses."""
    text = re.sub(r"\([^)]*\)", " ", html.unescape(raw).replace("\t", " "))
    text = re.sub(r"(^|\s)[-+]?\s*(Chủ tọa( nam)?|Cử tri( ý kiến)?|(Ông|Bà) [A-ZĐ][^:]{0,30}?)\s*:", " ", text)
    text = re.sub(r"^\s*[-+]\s*", "", text)
    text = text.replace("…", " ").replace("...", " ").replace('"', " ")
    return " ".join(text.split())


def build_yodas(spec, folder, work):
    shard, file, audio_id, start, end = spec["shard"], spec["file"], spec["audio_id"], spec["start"], spec["end"]
    base = f"{HF}/espnet/yodas2.1/resolve/main/data/{shard}"
    captions = json.load(open(fetch(f"{base}/text/{file}.json", f"yodas-{shard}-{file}.json"), encoding="utf-8"))
    text = next(v["text"] for v in captions if v["audio_id"] == audio_id)
    transcript = []
    for key, caption in text.items():
        begin, finish = (int(t) / 100 for t in key.rsplit("-", 2)[1:])
        line = yodas_text(caption)
        if begin >= start and finish <= end and line:
            transcript.append({"language": "vi" if VIETNAMESE.search(line) else "en", "text": line})
    archive = fetch(f"{base}/audio/{file}.tar.gz", f"yodas-{shard}-{file}.tar.gz")
    source = os.path.join(work, "video.wav")
    with tarfile.open(archive, "r|gz") as tar:
        for member in tar:
            if os.path.basename(member.name) == f"{audio_id}.wav":
                with open(source, "wb") as out:
                    out.write(tar.extractfile(member).read())
                break
    cut = os.path.join(work, "cut.wav")
    subprocess.run(
        ["ffmpeg", "-loglevel", "error", "-y", "-i", source, "-ss", str(start), "-to", str(end), "-ac", "1", "-ar", str(RATE), cut],
        check=True,
    )
    return cut, transcript


BUILDERS = {
    "ami": build_ami, "fleurs": build_fleurs, "common-voice": build_common_voice, "icsi": build_icsi, "yodas": build_yodas,
}


def main(only):
    folders = [os.path.join(root, name) for root in SETS for name in sorted(os.listdir(root))]
    for folder in folders:
        name = os.path.basename(folder)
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
