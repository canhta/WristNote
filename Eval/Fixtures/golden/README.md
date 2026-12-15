# Golden set

Real recordings with reviewed gold Notes. They are used only to decide between Engines, models or prompts (ADR-0008). Tune prompts on `../dev`, never here.

**This folder is public.** Audio, transcripts and gold Notes are committed, and so are their sources. Treat golden scores as indicative, and refresh the set with new recordings if results start to look tuned-to.

## Where the recordings come from

Nobody records for this set. Every fixture is a window of real speech that its publisher released under CC0, CC BY or the public domain, with a transcript written by people. The sources, their licences and the evidence are in `docs/research/golden-sources.md`; credit and changes are in `../ATTRIBUTION.md`.

- **ICSI Meeting Corpus** (CC BY 4.0): real weekly meetings of research teams at ICSI, Berkeley, 2000 to 2002, with the corpus's time-aligned transcripts. All participants signed a consent form and knew the recordings would be published.
- **YODAS2** (CC BY 4.0, from YouTube videos released under CC BY): Vietnamese and mixed Vietnamese–English speech with the captions the channel uploaded.

The audio is not from a Watch microphone. ICSI is close-talking headsets (mixed, or one speaker's own) or one desktop microphone on the table; YODAS is whatever the channel recorded. Device conditions (wrist, pocket, screen off) come from the device spikes (#7), not from this set.

## Fixture

One folder per fixture, `<kind>-<nn>-<language>`, for example `meeting-07-en`. No names or topics in folder names.

- `source.json`: where the speech comes from and which window (`../fetch-real.py` documents the fields)
- `audio.m4a`: the window, in the Watch Chunk format (AAC, mono, 16 kHz)
- `gold.json`: the gold Note, schema 2 (`../GOLD.md`)

`fetch-real.py` rebuilds `audio.m4a` and the gold Note's `transcript` from the source:

```sh
Eval/Fixtures/fetch-real.py meeting-07-en      # one fixture; no argument rebuilds every real fixture, dev and golden
```

It downloads only from hosts that permit it (groups.inf.ed.ac.uk, Hugging Face). Audio is never downloaded from YouTube: YouTube's Terms forbid it, even for a CC BY video. A YODAS shard is about 1.4 GB.

## Taxonomy

- Kinds: `memo`, `meeting`, `lecture`. A golden memo is a memo-like clip: one speaker for about one to two minutes, a status update or a short stretch of a talk, with the speaker as the Wearer (`owner: "me"` for what they will do). An ICSI memo is that speaker's own headset, silent outside their segments, so other voices drop out.
- Languages: `en`, `accent` (Vietnamese-accented English), `vi`, `mixed` (Vietnamese and English). Non-native English from other first languages (many ICSI speakers) is `en`: `accent` means a Vietnamese accent only.
- Conditions, one per fixture, the first that applies:
  - `far-mic`: one desktop microphone on the table;
  - `long`: 30 minutes or more;
  - `overlap`: two or more people speak at once for at least 20% of the speech time, measured from the transcript's segment times;
  - `diacritics`: many names with Vietnamese diacritics;
  - `clean` otherwise. For YODAS, "clean" means no condition was identified; nobody listened for noise.
- Meetings have no Wearer, as in dev's AMI fixtures: what someone takes on is a Follow-up, owned by the person's name when it is said and `others` when not.
- `recordedAt` is when the source was recorded, in its own time zone, from the corpus (ICSI) or approximately (YODAS gives no date). With an approximate date, no gold Item has a `due` day.

## Current set

| Kind | en | accent | vi | mixed |
|---|---|---|---|---|
| meeting | 10 (clean 6, far-mic 2, overlap 1, long 1) | 0 | 1 (diacritics) | 0 |
| memo | 11 (clean) | 0 | 1 (clean) | 2 (clean) |
| lecture | 0 | 0 | 0 | 1 (clean) |

Gaps, and why (details in `docs/research/golden-sources.md`): no open source has real Vietnamese-accented English with a human transcript, and none has a real mixed Vietnamese–English meeting. The YODAS Vietnamese captions are mostly machine captions uploaded as "manual"; only a few videos have captions a person wrote.

## Adding a fixture

1. The source is CC0, CC BY or public domain, with primary evidence in `docs/research/golden-sources.md`, and the audio comes from a host that permits downloading.
2. It has a transcript written by people: the corpus's transcript or the captions the publisher uploaded. A clip without one is not used, and no model writes one.
3. Add `source.json`, run `fetch-real.py` for the fixture, and check the transcript lines are the speech of that window.
4. Write `gold.json` by hand from the transcript (`../GOLD.md`), with `"reviewed": false`. Never from the output of an Engine or any model, and never with `eval draft-gold`.
5. Someone who did not write it reviews it against the checklist in `../GOLD.md` and sets `"reviewed": true`, or sends corrections.
6. Credit the source in `../ATTRIBUTION.md`. Don't run golden to check your work.

## Removal

If a speaker or a publisher asks for a recording to be removed, delete the fixture in a new commit, note it on #9 without their name, and tell them that copies in git history cannot be recalled.
