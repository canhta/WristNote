# Attribution

Eval fixtures may include speech, noise and music from third-party sources, but only material released under **CC0**, **CC BY** or the public domain. Non-commercial (NC), share-alike (SA) and no-derivatives (ND) material is never committed. Licences were checked against primary sources in docs/research/eval-methodology.md §6, and the noise and music licences against the file pages named below.

| Corpus | Licence | Allowed |
|---|---|---|
| AMI Meeting Corpus (signals, transcripts, manual annotations) | CC BY 4.0 | Yes, attribution below |
| Mozilla Common Voice, Vietnamese | CC0-1.0 | Yes |
| FLEURS (`vi_vn`, `en_us`) | CC BY 4.0 | Yes, attribution below |
| VIVOS | CC BY-NC-SA 4.0 | **No** |
| Noise and music in `noise/` | CC0 | Yes, listed below |

Every fixture built from a corpus has a `source.json` that says which clips it holds and `fetch-real.py` rebuilds its audio and `transcript` from the source. CC BY requires credit, a link to the licence and a note of changes: they are below.

## Corpora

### AMI Meeting Corpus (CC BY 4.0)

- Credit: the AMI Meeting Corpus, © University of Edinburgh and the AMI consortium; Carletta et al., "The AMI Meeting Corpus: A Pre-announcement", MLMI 2005. Licence: <https://creativecommons.org/licenses/by/4.0/>. Corpus: <https://groups.inf.ed.ac.uk/ami/corpus/>.
- Audio and transcript: the individual headset microphones (`ihm`, test split) of the Hugging Face copy `edinburghcstr/ami` (CC BY 4.0).
- Gold Items: written for this repository from the corpus's manual annotations (abstractive summaries, v1.6.2: DECISIONS and ACTIONS, CC BY 4.0) checked against the transcript. No wearer is identified in an AMI meeting, so there are no Commitments or Asks: an action given to someone else is a Follow-up whose owner is `others`.
- Changes: each fixture is one window of the meeting; the headset channels are laid on a timeline and mixed to mono, 16 kHz, AAC; the transcript is the corpus's words, lower-cased with sentence capitals, without fillers (uh, um, mm-hmm).

| Fixture | Meeting | Window |
|---|---|---|
| `meeting-ami-is1009a-kickoff` | IS1009a | 50 s to 806 s |
| `meeting-ami-ts3003a-project-finance` | TS3003a | 1107 s to 1476 s |
| `meeting-ami-es2004b-long` | ES2004b | the whole meeting, 0 s to 2342 s (39 min) |

### FLEURS (CC BY 4.0)

- Credit: Conneau et al., "FLEURS: Few-shot Learning Evaluation of Universal Representations of Speech", SLT 2022, <https://arxiv.org/abs/2205.12446>; dataset `google/fleurs`. Licence: <https://creativecommons.org/licenses/by/4.0/>.
- Changes: seven clips from the `dev` split of each fixture joined with 0.6 s of silence, converted to mono 16 kHz AAC. The text is the corpus's `raw_transcription`. The clips are listed in each fixture's `source.json`.

| Fixture | Config |
|---|---|
| `lecture-fleurs-vi-set1`, `-set2`, `-set3` | `vi_vn` |
| `lecture-fleurs-en-set1`, `-set2` | `en_us` |

### Mozilla Common Voice 17.0, Vietnamese (CC0-1.0)

- Credit is not required; thanks to the contributors. Licence: <https://creativecommons.org/publicdomain/zero/1.0/>. Taken from the mirror `fsicoli/common_voice_17_0` (`test` split, clips listed in `source.json`).
- Changes: twelve clips of each fixture joined with 0.6 s of silence, converted to mono 16 kHz AAC. The text is the corpus's `sentence`.

| Fixture |
|---|
| `memo-commonvoice-vi-set1`, `memo-commonvoice-vi-set2` |

## Noise and music in `noise/` (CC0)

Cut, converted to mono 16 kHz AAC and looped by `make-audio.sh` to mix under synthetic speech.

| File | Source | Licence |
|---|---|---|
| `cafe.m4a` | "Cafe ambiance" by Marble Toast, <https://commons.wikimedia.org/wiki/File:Cafe_ambiance.ogg>, 120 s from 0:30 | CC0 |
| `street.m4a` | "London Street" (#641) by Joseph Sardin, <https://bigsoundbank.com/london-street-s0641.html>, 120 s from 0:10 | CC0 |
| `traffic.m4a` | "Parisian Ring Road #1" (#1080) by Joseph Sardin, <https://bigsoundbank.com/parisian-ring-road-s1080.html> | CC0 |
| `bar.m4a` | "Atmosphere Bar #2" (#481) by David Greck, <https://bigsoundbank.com/atmosphere-bar-2-s0481.html>, used as room tone | CC0 |
| `music.m4a` | Bach, Well-Tempered Clavier, Book 1, Prelude No. 1 in C major, BWV 846, played by Kimiko Ishizaka, <https://commons.wikimedia.org/wiki/File:Kimiko_Ishizaka_-_Bach_-_Well-Tempered_Clavier,_Book_1_-_01_Prelude_No._1_in_C_major,_BWV_846.ogg>, first 150 s | CC0 |

## Public-domain text

`lecture-long-candle` is spoken by a macOS voice from Michael Faraday, "The Chemical History of a Candle" (1861), Lecture I, from Project Gutenberg eBook #14474 (public domain). The inserted classroom lines are written for this repository.

## Synthetic fixtures

Every other fixture is synthetic: macOS `say` voices reading scripts written for this repository, augmented by `make-audio.sh` (noise, far microphone, overlap, speed, music, silence). No third-party speech. The `accent` fixtures are English voices reading text respelled the way a Vietnamese speaker tends to say it (an approximation, not recorded accented speech).
