# Golden set

Real recordings with reviewed gold Notes. They are used only to decide between Engines, models or prompts (ADR-0008). Tune prompts on `../dev`, never here.

**This folder is public.** Audio, transcripts and gold Notes are committed, and so are their sources. Treat golden scores as indicative, and refresh the set with new recordings if results start to look tuned-to.

## Where the recordings come from

Nobody records for this set. Every fixture is a window of real speech that its publisher released under CC0, CC BY or the public domain, with a transcript written by people. The sources, their licences and the evidence are in `docs/research/golden-sources.md`; credit and changes are in `../ATTRIBUTION.md`.

- **ICSI Meeting Corpus** (CC BY 4.0): real weekly meetings of research teams at ICSI, Berkeley, 2000 to 2002, with the corpus's time-aligned transcripts. All participants signed a consent form and knew the recordings would be published.
- **AMI Meeting Corpus** (CC BY 4.0), with the corpus's human transcripts, from the Hugging Face copy, memo-like clips only: the non-scenario meetings (`EN20xx`, real meetings of research groups at Edinburgh; `IB40xx`, real meetings at IDIAP) and the design-scenario meetings (`ES`, `IS`, `TS`: role-played teams designing a remote control, unscripted speech), none from a series dev uses (ES2004, IS1009, TS3003).
- **YODAS2** (CC BY 4.0, from YouTube videos released under CC BY): Vietnamese and mixed Vietnamese–English speech with the captions the channel uploaded.

The audio is not from a Watch microphone. ICSI is close-talking headsets (mixed, or one speaker's own) or one desktop microphone on the table; AMI is one speaker's own headset; YODAS is whatever the channel recorded. Device conditions (wrist, pocket, screen off) come from the device spikes (#7), not from this set.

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

- Kinds: `memo`, `meeting`, `lecture`. A golden memo is a memo-like clip: one speaker for about half a minute to two and a half minutes, a status update or a short stretch of a talk, with the speaker as the Wearer (`owner: "me"` for what they will do). An ICSI or AMI memo is that speaker's own headset, silent outside their segments, so other voices drop out: what others promised them is a Follow-up only when the speaker says it.
- Languages: `en`, `accent` (Vietnamese-accented English), `vi`, `mixed` (Vietnamese and English). Non-native English from other first languages (many ICSI speakers) is `en`: `accent` means a Vietnamese accent only.
- Conditions, one per fixture, the first that applies:
  - `far-mic`: one desktop microphone on the table;
  - `long`: 30 minutes or more;
  - `overlap`: two or more people speak at once for at least 20% of the speech time, measured from the transcript's segment times;
  - `diacritics`: many names with Vietnamese diacritics;
  - `clean` otherwise. For YODAS, "clean" means no condition was identified; nobody listened for noise.
- Meetings have no Wearer, as in dev's AMI fixtures: what someone takes on is a Follow-up, owned by the person's name when it is said and `others` when not.
- `recordedAt` is when the source was recorded, in its own time zone, from the corpus (ICSI) or approximately (YODAS and AMI give no date; AMI's is 2005-06-01 in `Europe/London`). With an approximate date, no gold Item has a `due` day.

## Current set

| Kind | en | accent | vi | mixed |
|---|---|---|---|---|
| meeting | 10 (clean 6, far-mic 2, overlap 1, long 1) | 0 | 1 (diacritics) | 0 |
| memo | 240 (clean) | 0 | 1 (clean) | 2 (clean) |
| lecture | 0 | 0 | 0 | 1 (clean) |

Gaps, and why (details in `docs/research/golden-sources.md`): no open source has real Vietnamese-accented English with a human transcript, and none has a real mixed Vietnamese–English meeting. The YODAS Vietnamese captions are mostly machine captions uploaded as "manual"; only a few videos have captions a person wrote.

## Size

The set is sized for Commitment recall, the product's main promise (#93). Only memos carry Commitments, so the number that matters is how many Commitment Items the set holds, not how many fixtures.

- The #20 decision record (`Eval/Results/golden-compare-20261216T052458Z.md`) had 20 Commitments in 10 memos. It resolved a Commitment recall difference of 22.8 points in the paired comparison, and 32.4 points on the line "Two systems on these fixtures differ detectably only by more than" (two independent systems, 95% confidence, 80% power).
- A minimum detectable difference is 2.80 standard errors, and the bootstrap standard error of a recall pooled over Items falls as 1/√n when fixtures hold similar numbers of Items. So a 10-point paired difference needs about 20 × (22.8 / 10)² ≈ 104 Commitments, and 10 points on the independent line about 20 × (32.4 / 10)² ≈ 210.
- The first growth, to 99 Commitments in 54 memos, measured 18.6 points on the independent line (`Eval/Results/golden-20261218T155956Z.md` and `golden-20261218T141953Z.md`, 3 runs each). Scaled by 1/√n, 10 points needs about (18.6 / 10)² × 99 ≈ 340 Commitments.
- The set holds 339 Commitments in 243 memos (168 ICSI, 168 AMI, 3 YODAS), every gold Note reviewed by someone who did not write it. The AMI design-scenario meetings were added in the second round because the real meetings the Hugging Face copy can serve ran out (`docs/research/golden-sources.md`). Measured on 255 fixtures, reference transcripts, 3 runs (`Eval/Results/golden-20261219T101054Z.md`): 8.8 points for Commitment recall on the independent line (recall 65.7%), under the 10-point target.

## Adding a fixture

1. The source is CC0, CC BY or public domain, with primary evidence in `docs/research/golden-sources.md`, and the audio comes from a host that permits downloading.
2. It has a transcript written by people: the corpus's transcript or the captions the publisher uploaded. A clip without one is not used, and no model writes one.
3. Add `source.json`, run `fetch-real.py` for the fixture, and check the transcript lines are the speech of that window.
4. Write `gold.json` by hand from the transcript (`../GOLD.md`), with `"reviewed": false`. Never from the output of an Engine or any model.
5. Someone who did not write it reviews it against the checklist in `../GOLD.md` and sets `"reviewed": true`, or sends corrections.
6. Credit the source in `../ATTRIBUTION.md`. Don't run golden to check your work.

## Removal

If a speaker or a publisher asks for a recording to be removed, delete the fixture in a new commit, note it on #9 without their name, and tell them that copies in git history cannot be recalled.
