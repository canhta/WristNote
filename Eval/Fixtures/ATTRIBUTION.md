# Attribution

Eval fixtures, dev and golden, may include speech, noise and music from third-party sources, but only material released under **CC0**, **CC BY** or the public domain. Non-commercial (NC), share-alike (SA) and no-derivatives (ND) material is never committed, and neither is a Standard YouTube Licence video. Licences were checked against primary sources in docs/research/eval-methodology.md §6 (dev corpora) and docs/research/golden-sources.md (golden sources), and the noise and music licences against the file pages named below.

| Corpus | Licence | Allowed |
|---|---|---|
| AMI Meeting Corpus (signals, transcripts, manual annotations) | CC BY 4.0 | Yes, attribution below (dev and golden) |
| ICSI Meeting Corpus (signals, transcripts) | CC BY 4.0 | Yes, attribution below (golden) |
| YODAS2 (`espnet/yodas2.1`), videos released under CC BY | CC BY 4.0 (dataset), CC BY 3.0 (videos) | Yes, attribution below (golden) |
| Mozilla Common Voice, Vietnamese | CC0-1.0 | Yes |
| FLEURS (`vi_vn`, `en_us`) | CC BY 4.0 | Yes, attribution below |
| VIVOS | CC BY-NC-SA 4.0 | **No** |
| Noise and music in `noise/` | CC0 | Yes, listed below |

Every fixture built from a corpus has a `source.json` that says which clips it holds and `fetch-real.py` rebuilds its audio and `transcript` from the source. CC BY requires credit, a link to the licence and a note of changes: they are below.

## Corpora

### AMI Meeting Corpus (CC BY 4.0)

- Credit: the AMI Meeting Corpus, © University of Edinburgh and the AMI consortium; Carletta et al., "The AMI Meeting Corpus: A Pre-announcement", MLMI 2005. Licence: <https://creativecommons.org/licenses/by/4.0/>. Corpus: <https://groups.inf.ed.ac.uk/ami/corpus/>.
- Audio and transcript (dev): the individual headset microphones (`ihm`, test split) of the Hugging Face copy `edinburghcstr/ami` (CC BY 4.0).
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

### ICSI Meeting Corpus (CC BY 4.0), golden

- Credit: the ICSI Meeting Corpus, International Computer Science Institute, Berkeley; Janin et al., "The ICSI Meeting Corpus", ICASSP 2003. Licence: <https://creativecommons.org/licenses/by/4.0/>. Corpus and licence statement: <https://groups.inf.ed.ac.uk/ami/icsi/>.
- Audio: the headset mix (`ICSIsignals/NXT/<meeting>.interaction.wav`), one desktop PZM channel, or one participant's own headset channel (`ICSIsignals/SPH/<meeting>/<channel>.sph`), from groups.inf.ed.ac.uk. Transcript: the original MRT transcripts (`ICSI_original_transcripts.zip`).
- Gold Items: written for this repository from the transcript. Speakers are named only as the speech names them.
- Changes: each fixture is one window of the meeting, converted to mono 16 kHz AAC; a memo keeps only its speaker's headset, silent outside their segments; the transcript is the corpus's segments that fall wholly inside the window, without digit-reading segments, annotations and fillers, with spelled letters joined (O_ K → OK).

| Fixture | Meeting | Window | Microphone |
|---|---|---|---|
| `meeting-01-en` | Bed006 | 3085 s to 3740 s | headset mix |
| `meeting-02-en` | Bed014 | 2128 s to 2560 s | headset mix |
| `meeting-03-en` | Bmr029 | 1421 s to 1900 s | headset mix |
| `meeting-04-en` | Bns003 | 26 s to 546 s | headset mix |
| `meeting-05-en` | Bed012 | 1878 s to 2420 s | headset mix |
| `meeting-06-en` | Bed010 | 2700 s to 3175 s | headset mix |
| `meeting-07-en` | Bmr002 | 1241 s to 1720 s | headset mix |
| `meeting-08-en` | Btr002 | 1167 s to 1700 s | desktop PZM, chanA |
| `meeting-09-en` | Bro007 | 1039 s to 1500 s | desktop PZM, chanE |
| `meeting-10-en` | Buw001 | 2200 s to 4010 s (30 min) | headset mix |
| `memo-01-en` | Bmr023 | 1067 s to 1192 s | headset of me018 |
| `memo-02-en` | Bmr027 | 2311 s to 2393 s | headset of me013 |
| `memo-03-en` | Bed005 | 1989 s to 2045 s | headset of me010 |
| `memo-04-en` | Bmr012 | 2146 s to 2221 s | headset of mn009 |
| `memo-05-en` | Bmr006 | 1645 s to 1751 s | headset of mn005 |
| `memo-06-en` | Bro027 | 4037 s to 4109 s | headset of me013 |
| `memo-07-en` | Bro024 | 446 s to 504 s | headset of me026 |
| `memo-08-en` | Bro014 | 248 s to 359 s | headset of me018 |
| `memo-09-en` | Bmr016 | 13 s to 78 s | headset of me011 |
| `memo-10-en` | Bmr013 | 2139 s to 2257 s | headset of fe008 |
| `memo-11-en` | Bro019 | 731 s to 851 s | headset of mn052 |
| `memo-15-en` | Bro011 | 1833 s to 1982 s | headset of me018 |
| `memo-16-en` | Bns002 | 5646 s to 5769 s | headset of mn082 |
| `memo-17-en` | Bed013 | 862 s to 972 s | headset of me003 |
| `memo-18-en` | Bed003 | 3010 s to 3158 s | headset of mn015 |
| `memo-19-en` | Bro022 | 2516 s to 2584 s | headset of mn052 |
| `memo-20-en` | Bro027 | 562 s to 617 s | headset of me018 |
| `memo-21-en` | Bro016 | 2216 s to 2241 s | headset of me013 |
| `memo-22-en` | Bmr016 | 2394 s to 2443 s | headset of fe008 |
| `memo-23-en` | Bro003 | 561 s to 658 s | headset of me013 |
| `memo-24-en` | Bro024 | 102 s to 242 s | headset of me026 |
| `memo-25-en` | Bmr006 | 3922 s to 3953 s | headset of me013 |
| `memo-26-en` | Bmr020 | 2203 s to 2256 s | headset of fe008 |
| `memo-27-en` | Bro019 | 1073 s to 1107 s | headset of mn052 |
| `memo-28-en` | Bmr026 | 80 s to 164 s | headset of mn017 |
| `memo-29-en` | Bmr026 | 198 s to 323 s | headset of me011 |
| `memo-30-en` | Bmr025 | 400 s to 521 s | headset of me011 |
| `memo-31-en` | Bmr018 | 992 s to 1060 s | headset of me011 |
| `memo-32-en` | Bmr007 | 648 s to 734 s | headset of mn005 |
| `memo-33-en` | Bmr006 | 3776 s to 3827 s | headset of fe008 |
| `memo-56-en` | Bmr014 | 857 s to 927 s | headset of fe008 |
| `memo-57-en` | Bed017 | 1098 s to 1129 s | headset of mn059 |
| `memo-58-en` | Bro028 | 1382 s to 1444 s | headset of me018 |

### AMI Meeting Corpus (CC BY 4.0), golden

- Credit and licence as for the dev fixtures above. Golden uses only the non-scenario meetings (`EN20xx`: real meetings of Edinburgh research groups) and none of the meetings dev uses.
- Audio and transcript: one participant's individual headset (`ihm`) utterances from the Hugging Face copy `edinburghcstr/ami`, from the split that holds the meeting.
- Gold Items: written for this repository from the transcript. The participant is the Wearer of a memo-like clip.
- Changes: each fixture is one window of the meeting holding only that participant's utterances, laid on a timeline (silent between them), converted to mono 16 kHz AAC; the transcript is their words, lower-cased with sentence capitals, without fillers (uh, um, mm-hmm).

| Fixture | Meeting | Split | Window | Microphone |
|---|---|---|---|---|
| `memo-34-en` | EN2003a | train | 80 s to 255 s | headset of MEE075 |
| `memo-35-en` | EN2003a | train | 1905 s to 2134 s | headset of MEE075 |
| `memo-36-en` | EN2001a | train | 4875 s to 5033 s | headset of MEO069 |
| `memo-37-en` | EN2001e | train | 3202 s to 3304 s | headset of MEO069 |
| `memo-38-en` | EN2004a | train | 1577 s to 1657 s | headset of FEE078 |
| `memo-39-en` | EN2004a | train | 2255 s to 2365 s | headset of FEE078 |
| `memo-40-en` | EN2009b | train | 1511 s to 1694 s | headset of MEE094 |
| `memo-41-en` | EN2009b | train | 224 s to 306 s | headset of FEE083 |
| `memo-42-en` | EN2009b | train | 305 s to 458 s | headset of MEE095 |
| `memo-43-en` | EN2009c | train | 1561 s to 1714 s | headset of MEE095 |
| `memo-44-en` | EN2002b | test | 601 s to 669 s | headset of MEE073 |
| `memo-45-en` | EN2002b | test | 266 s to 319 s | headset of FEO070 |
| `memo-46-en` | EN2001e | train | 3532 s to 3598 s | headset of MEE067 |
| `memo-47-en` | EN2002d | test | 1670 s to 1707 s | headset of FEO072 |
| `memo-48-en` | EN2002c | test | 401 s to 481 s | headset of MEE071 |
| `memo-49-en` | EN2005a | train | 5201 s to 5285 s | headset of FEE085 |
| `memo-50-en` | EN2002c | test | 752 s to 813 s | headset of MEE073 |
| `memo-51-en` | EN2001e | train | 2245 s to 2317 s | headset of MEE067 |
| `memo-52-en` | EN2001d | train | 1544 s to 1652 s | headset of MEO069 |
| `memo-53-en` | EN2003a | train | 1620 s to 1790 s | headset of MEE075 |
| `memo-54-en` | EN2009c | train | 495 s to 583 s | headset of FEE083 |
| `memo-55-en` | EN2009b | train | 1216 s to 1332 s | headset of FEE083 |

### YODAS2 (CC BY 4.0; videos CC BY 3.0), golden

- Credit: Li et al., "YODAS: YouTube-Oriented Dataset for Audio and Speech", ASRU 2023, <https://arxiv.org/abs/2406.00899>; dataset `espnet/yodas2.1` (<https://huggingface.co/datasets/espnet/yodas2.1>), CC BY 4.0, <https://creativecommons.org/licenses/by/4.0/>. The videos were released on YouTube by their original uploaders under CC BY 3.0, <https://creativecommons.org/licenses/by/3.0/>. YODAS's ids are not YouTube ids, so the uploaders can only be credited as "the original YouTube uploader": the channel of the voter meeting below, and the channel Hà Viết Blog (named in its speech).
- Audio and text: shard `vi000` (subtitles the channel uploaded), from Hugging Face; never from YouTube.
- Gold Items: written for this repository from the captions.
- Changes: each fixture is one window of the video, converted to mono 16 kHz AAC; the transcript is the captions that fall wholly inside the window, without list dashes, speaker labels ("Chủ tọa:", "Cử tri:"), notes and glosses in brackets, ellipses and quotation marks.

| Fixture | YODAS id (text file) | Window |
|---|---|---|
| `meeting-11-vi` | `ltgd-OVucHM` (`00000084`), a ward voter meeting in Hà Nội, 2016 | 3103 s to 3840 s |
| `memo-12-vi` | `ltgd-OVucHM` (`00000084`), a nominee's statement | 2660 s to 2760 s |
| `memo-13-mixed` | `y_RjIcIvAHI` (`00000131`), Hà Viết Blog | 0 s to 125 s |
| `memo-14-mixed` | `y_RjIcIvAHI` (`00000131`), Hà Viết Blog | 416 s to 531 s |
| `lecture-01-mixed` | `y_RjIcIvAHI` (`00000131`), Hà Viết Blog | 531 s to 1060 s |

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
