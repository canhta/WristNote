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
| `memo-59-en` | Bmr007 | 1738 s to 1887 s | headset of me011 |
| `memo-60-en` | Bmr001 | 1067 s to 1211 s | headset of me011 |
| `memo-61-en` | Bmr006 | 1049 s to 1098 s | headset of me011 |
| `memo-62-en` | Bmr012 | 1454 s to 1598 s | headset of me011 |
| `memo-63-en` | Bmr022 | 580 s to 736 s | headset of me018 |
| `memo-64-en` | Bmr022 | 1398 s to 1517 s | headset of me011 |
| `memo-65-en` | Bmr014 | 310 s to 417 s | headset of me011 |
| `memo-66-en` | Bmr014 | 589 s to 669 s | headset of me011 |
| `memo-67-en` | Bmr008 | 2626 s to 2764 s | headset of me011 |
| `memo-68-en` | Bmr028 | 95 s to 249 s | headset of me011 |
| `memo-69-en` | Bmr028 | 691 s to 851 s | headset of me011 |
| `memo-70-en` | Bmr031 | 325 s to 468 s | headset of me011 |
| `memo-71-en` | Bmr011 | 1648 s to 1734 s | headset of fe008 |
| `memo-72-en` | Bmr011 | 1826 s to 1936 s | headset of fe008 |
| `memo-73-en` | Bmr011 | 1942 s to 2047 s | headset of fe008 |
| `memo-74-en` | Bmr011 | 2290 s to 2395 s | headset of fe008 |
| `memo-75-en` | Bed010 | 1302 s to 1384 s | headset of mn015 |
| `memo-76-en` | Bed010 | 1441 s to 1523 s | headset of mn015 |
| `memo-77-en` | Bed010 | 1900 s to 2059 s | headset of mn015 |
| `memo-78-en` | Bmr003 | 3276 s to 3383 s | headset of me011 |
| `memo-79-en` | Bed005 | 240 s to 306 s | headset of mn015 |
| `memo-80-en` | Bed009 | 1463 s to 1579 s | headset of mn015 |
| `memo-81-en` | Bed014 | 257 s to 393 s | headset of me010 |
| `memo-82-en` | Bmr002 | 1729 s to 1871 s | headset of me011 |
| `memo-83-en` | Bmr015 | 1525 s to 1680 s | headset of mn005 |
| `memo-84-en` | Bmr020 | 1351 s to 1424 s | headset of me001 |
| `memo-85-en` | Bmr023 | 494 s to 625 s | headset of me018 |
| `memo-86-en` | Bmr024 | 1803 s to 1959 s | headset of me011 |
| `memo-87-en` | Bmr027 | 35 s to 195 s | headset of me011 |
| `memo-88-en` | Bmr012 | 312 s to 447 s | headset of me001 |
| `memo-89-en` | Bmr028 | 381 s to 522 s | headset of me013 |
| `memo-90-en` | Bro003 | 3842 s to 3990 s | headset of me018 |
| `memo-91-en` | Bmr028 | 3104 s to 3252 s | headset of fe016 |
| `memo-92-en` | Bmr030 | 856 s to 1016 s | headset of me011 |
| `memo-93-en` | Bmr031 | 1081 s to 1188 s | headset of me018 |
| `memo-94-en` | Bmr031 | 1306 s to 1454 s | headset of me018 |
| `memo-95-en` | Bro003 | 4028 s to 4125 s | headset of me018 |
| `memo-96-en` | Bro010 | 67 s to 192 s | headset of mn007 |
| `memo-97-en` | Bro012 | 774 s to 932 s | headset of me018 |
| `memo-98-en` | Bro013 | 1692 s to 1827 s | headset of me026 |
| `memo-99-en` | Bro014 | 2714 s to 2860 s | headset of mn007 |
| `memo-149-en` | Bed006 | 239 s to 349 s | headset of fe046 |
| `memo-150-en` | Bed016 | 948 s to 975 s | headset of fe004 |
| `memo-151-en` | Bmr002 | 2232 s to 2378 s | headset of me011 |
| `memo-152-en` | Bmr006 | 1370 s to 1525 s | headset of me018 |
| `memo-153-en` | Bmr007 | 2903 s to 3054 s | headset of me011 |
| `memo-154-en` | Bmr019 | 2131 s to 2241 s | headset of fe016 |
| `memo-155-en` | Bmr025 | 29 s to 177 s | headset of me011 |
| `memo-156-en` | Btr001 | 3624 s to 3757 s | headset of fe008 |
| `memo-157-en` | Bro018 | 781 s to 938 s | headset of fn002 |
| `memo-158-en` | Bro016 | 238 s to 340 s | headset of me018 |
| `memo-159-en` | Bro022 | 71 s to 191 s | headset of me006 |
| `memo-160-en` | Bro019 | 143 s to 301 s | headset of me018 |
| `memo-161-en` | Bro019 | 360 s to 476 s | headset of me018 |
| `memo-162-en` | Bro022 | 345 s to 469 s | headset of me026 |
| `memo-163-en` | Bro022 | 2119 s to 2264 s | headset of mn007 |
| `memo-164-en` | Bro026 | 42 s to 127 s | headset of mn052 |
| `memo-165-en` | Bro026 | 1242 s to 1392 s | headset of mn052 |
| `memo-166-en` | Buw001 | 1672 s to 1815 s | headset of fe041 |
| `memo-191-en` | Bns003 | 2218 s to 2343 s | headset of mn082 |
| `memo-192-en` | Bed002 | 1020 s to 1166 s | headset of mn015 |
| `memo-193-en` | Bed011 | 2847 s to 2910 s | headset of me045 |
| `memo-194-en` | Bmr009 | 2615 s to 2761 s | headset of fe016 |
| `memo-195-en` | Bed015 | 4699 s to 4760 s | headset of mn015 |
| `memo-196-en` | Bed016 | 1161 s to 1286 s | headset of me010 |
| `memo-197-en` | Bmr003 | 442 s to 552 s | headset of me025 |
| `memo-198-en` | Bmr011 | 2730 s to 2786 s | headset of fe016 |
| `memo-199-en` | Bmr026 | 1082 s to 1223 s | headset of me013 |
| `memo-200-en` | Bmr029 | 1938 s to 2047 s | headset of mn017 |
| `memo-201-en` | Bns003 | 721 s to 866 s | headset of fn083 |
| `memo-202-en` | Bro003 | 3323 s to 3438 s | headset of fn002 |
| `memo-203-en` | Bro012 | 1576 s to 1661 s | headset of me018 |
| `memo-204-en` | Bro018 | 2153 s to 2294 s | headset of me018 |
| `memo-205-en` | Bed002 | 3381 s to 3525 s | headset of mn015 |
| `memo-206-en` | Bed009 | 1637 s to 1785 s | headset of mn048 |
| `memo-207-en` | Bed015 | 1284 s to 1422 s | headset of me010 |
| `memo-208-en` | Bmr005 | 1131 s to 1274 s | headset of mn005 |
| `memo-209-en` | Bmr005 | 2590 s to 2617 s | headset of mn005 |
| `memo-210-en` | Bmr007 | 3196 s to 3277 s | headset of fe008 |
| `memo-211-en` | Bmr014 | 1175 s to 1285 s | headset of mn014 |
| `memo-212-en` | Bmr021 | 1448 s to 1598 s | headset of mn017 |
| `memo-213-en` | Bmr029 | 930 s to 1043 s | headset of mn017 |
| `memo-214-en` | Bmr031 | 1534 s to 1608 s | headset of mn014 |
| `memo-215-en` | Bns001 | 683 s to 828 s | headset of mn082 |
| `memo-216-en` | Bns001 | 2187 s to 2258 s | headset of mn082 |
| `memo-217-en` | Bns002 | 5 s to 141 s | headset of mn082 |
| `memo-218-en` | Bns003 | 881 s to 1014 s | headset of fn083 |
| `memo-219-en` | Bro014 | 2950 s to 3052 s | headset of me026 |
| `memo-220-en` | Bro023 | 3641 s to 3774 s | headset of mn007 |
| `memo-221-en` | Bro023 | 1689 s to 1824 s | headset of mn052 |

### AMI Meeting Corpus (CC BY 4.0), golden

- Credit and licence as for the dev fixtures above. Golden uses the non-scenario meetings (`EN20xx`: real meetings of Edinburgh research groups; `IB40xx`: real meetings at IDIAP) and, since #93's second round, the design-scenario meetings (`ES`, `IS`, `TS`: role-played, unscripted), but none of the series dev uses (ES2004, IS1009, TS3003).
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
| `memo-100-en` | EN2001e | train | 161 s to 238 s | headset of MEE067 |
| `memo-101-en` | EN2001e | train | 841 s to 908 s | headset of MEE067 |
| `memo-102-en` | EN2001e | train | 962 s to 1103 s | headset of MEE067 |
| `memo-103-en` | EN2001e | train | 1222 s to 1367 s | headset of MEE067 |
| `memo-104-en` | EN2001e | train | 1757 s to 1891 s | headset of MEO069 |
| `memo-105-en` | EN2001d | train | 535 s to 685 s | headset of MEE067 |
| `memo-106-en` | EN2001d | train | 3254 s to 3367 s | headset of MEO069 |
| `memo-107-en` | EN2001b | train | 3216 s to 3362 s | headset of MEO069 |
| `memo-108-en` | EN2001a | train | 3170 s to 3280 s | headset of MEE067 |
| `memo-109-en` | EN2002c | test | 2412 s to 2549 s | headset of FEO072 |
| `memo-110-en` | EN2001e | train | 2986 s to 3126 s | headset of MEE067 |
| `memo-111-en` | EN2001e | train | 3826 s to 3955 s | headset of MEO069 |
| `memo-112-en` | EN2001d | train | 2885 s to 3016 s | headset of MEE067 |
| `memo-113-en` | EN2001a | train | 4727 s to 4840 s | headset of FEO066 |
| `memo-114-en` | EN2001a | train | 1073 s to 1220 s | headset of MEO069 |
| `memo-115-en` | EN2001d | train | 2581 s to 2677 s | headset of FEO066 |
| `memo-116-en` | EN2001b | train | 3001 s to 3142 s | headset of FEO066 |
| `memo-117-en` | EN2001a | train | 2627 s to 2767 s | headset of FEO065 |
| `memo-118-en` | EN2002b | test | 1570 s to 1728 s | headset of MEE073 |
| `memo-119-en` | EN2002d | test | 660 s to 787 s | headset of MEE071 |
| `memo-120-en` | EN2003a | train | 841 s to 999 s | headset of MEE075 |
| `memo-121-en` | EN2003a | train | 2158 s to 2217 s | headset of MEE076 |
| `memo-122-en` | EN2004a | train | 3249 s to 3367 s | headset of FEE080 |
| `memo-123-en` | EN2009b | train | 508 s to 658 s | headset of MEE095 |
| `memo-124-en` | EN2009b | train | 1797 s to 1876 s | headset of MEE095 |
| `memo-125-en` | EN2009b | train | 2022 s to 2105 s | headset of MEE095 |
| `memo-126-en` | EN2009c | train | 1241 s to 1383 s | headset of MEE095 |
| `memo-127-en` | EN2009c | train | 1836 s to 1934 s | headset of MEE095 |
| `memo-128-en` | EN2009c | train | 2678 s to 2818 s | headset of MEE095 |
| `memo-129-en` | EN2009c | train | 1091 s to 1239 s | headset of MEE094 |
| `memo-130-en` | EN2009d | train | 800 s to 935 s | headset of FEE096 |
| `memo-131-en` | EN2009d | train | 4658 s to 4779 s | headset of FEE096 |
| `memo-132-en` | EN2005a | train | 4745 s to 4885 s | headset of FEE085 |
| `memo-133-en` | EN2009b | train | 1877 s to 2000 s | headset of MEE094 |
| `memo-134-en` | ES2006b | train | 15 s to 128 s | headset of FEE021 |
| `memo-135-en` | ES2006b | train | 2009 s to 2104 s | headset of FEE021 |
| `memo-136-en` | ES2008a | train | 891 s to 1041 s | headset of FEE029 |
| `memo-137-en` | ES2003a | train | 986 s to 1127 s | headset of MEE009 |
| `memo-138-en` | ES2002c | train | 2205 s to 2353 s | headset of FEE005 |
| `memo-139-en` | ES2005c | train | 2081 s to 2125 s | headset of MEO020 |
| `memo-140-en` | ES2005d | train | 43 s to 126 s | headset of MEE017 |
| `memo-141-en` | ES2006b | train | 1097 s to 1256 s | headset of FEE024 |
| `memo-142-en` | ES2006d | train | 1338 s to 1469 s | headset of FEE021 |
| `memo-143-en` | ES2008b | train | 1962 s to 2116 s | headset of FEE029 |
| `memo-144-en` | ES2008c | train | 1404 s to 1546 s | headset of FEE032 |
| `memo-145-en` | IB4002 | validation | 1659 s to 1775 s | headset of MIO091 |
| `memo-146-en` | IB4003 | validation | 1850 s to 1879 s | headset of FIE037 |
| `memo-147-en` | IB4004 | validation | 1945 s to 2098 s | headset of MIO036 |
| `memo-148-en` | IB4003 | validation | 1105 s to 1248 s | headset of MIO036 |
| `memo-167-en` | IS1008b | validation | 1575 s to 1734 s | headset of MIO086 |
| `memo-168-en` | IS1008b | validation | 556 s to 716 s | headset of MIO086 |
| `memo-169-en` | IS1008a | validation | 743 s to 903 s | headset of MIO086 |
| `memo-170-en` | IS1008c | validation | 338 s to 497 s | headset of FIE073 |
| `memo-171-en` | IS1008a | validation | 455 s to 568 s | headset of FIE073 |
| `memo-172-en` | TS3004c | validation | 505 s to 630 s | headset of MTD015UID |
| `memo-173-en` | TS3004c | validation | 1430 s to 1590 s | headset of MTD014ID |
| `memo-174-en` | TS3004c | validation | 1711 s to 1847 s | headset of MTD015UID |
| `memo-175-en` | TS3004d | validation | 252 s to 410 s | headset of MTD015UID |
| `memo-176-en` | ES2007b | train | 1232 s to 1373 s | headset of MEE025 |
| `memo-177-en` | ES2007d | train | 307 s to 456 s | headset of MEE025 |
| `memo-178-en` | ES2011b | validation | 33 s to 87 s | headset of FEE041 |
| `memo-179-en` | IB4001 | validation | 59 s to 204 s | headset of FIE038 |
| `memo-180-en` | ES2005c | train | 1251 s to 1372 s | headset of MEO020 |
| `memo-181-en` | EN2001a | train | 3338 s to 3470 s | headset of FEO066 |
| `memo-182-en` | EN2001d | train | 2376 s to 2523 s | headset of MEO069 |
| `memo-183-en` | EN2001e | train | 2899 s to 2951 s | headset of MEE068 |
| `memo-184-en` | EN2002a | test | 549 s to 698 s | headset of FEO072 |
| `memo-185-en` | EN2002a | test | 1357 s to 1513 s | headset of FEO072 |
| `memo-186-en` | EN2002a | test | 1678 s to 1835 s | headset of FEO072 |
| `memo-187-en` | EN2002b | test | 688 s to 760 s | headset of FEO070 |
| `memo-188-en` | EN2002c | test | 125 s to 191 s | headset of FEO072 |
| `memo-189-en` | EN2002d | test | 108 s to 146 s | headset of FEO072 |
| `memo-190-en` | EN2002d | test | 836 s to 947 s | headset of FEO072 |
| `memo-222-en` | EN2001a | train | 4296 s to 4399 s | headset of FEO066 |
| `memo-223-en` | EN2004a | train | 1972 s to 2035 s | headset of FEE080 |
| `memo-224-en` | EN2005a | train | 4060 s to 4117 s | headset of FEE083 |
| `memo-225-en` | EN2009b | train | 181 s to 216 s | headset of MEE095 |
| `memo-226-en` | EN2009b | train | 750 s to 900 s | headset of MEE095 |
| `memo-227-en` | EN2009c | train | 1714 s to 1799 s | headset of FEE083 |
| `memo-228-en` | EN2009d | train | 3481 s to 3548 s | headset of MEE094 |
| `memo-229-en` | EN2009c | train | 583 s to 613 s | headset of MEE095 |
| `memo-230-en` | ES2005b | train | 2003 s to 2095 s | headset of MEE017 |
| `memo-231-en` | ES2007c | train | 1257 s to 1314 s | headset of MEE027 |
| `memo-232-en` | ES2008c | train | 402 s to 464 s | headset of FEE030 |
| `memo-233-en` | ES2011b | validation | 1465 s to 1491 s | headset of FEE041 |
| `memo-234-en` | IB4003 | validation | 914 s to 977 s | headset of MIO036 |
| `memo-235-en` | IB4003 | validation | 1440 s to 1518 s | headset of MIO036 |
| `memo-236-en` | IB4004 | validation | 237 s to 299 s | headset of MIO036 |
| `memo-237-en` | IB4004 | validation | 561 s to 636 s | headset of MIO036 |
| `memo-238-en` | IB4004 | validation | 2302 s to 2377 s | headset of MIO036 |
| `memo-239-en` | IB4011 | validation | 1887 s to 1928 s | headset of MIO046 |
| `memo-240-en` | IB4011 | validation | 2238 s to 2287 s | headset of MIO046 |
| `memo-241-en` | IS1008d | validation | 621 s to 685 s | headset of MIO086 |
| `memo-242-en` | EN2002a | test | 486 s to 534 s | headset of FEO072 |
| `memo-243-en` | EN2002a | test | 903 s to 959 s | headset of FEO072 |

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

Every other fixture is synthetic: macOS `say` voices, and in Vietnamese meetings one Piper voice, reading scripts written for this repository, augmented by `make-audio.sh` (noise, far microphone, overlap, speed, music, silence). No third-party recordings. The Piper voice is `vi_VN-vais1000-medium` from <https://huggingface.co/rhasspy/piper-voices>, trained on VAIS1000 (CC BY 4.0, <https://creativecommons.org/licenses/by/4.0/>); its speech is pitched for a second speaker. The `accent` fixtures are English voices reading text respelled the way a Vietnamese speaker tends to say it (an approximation, not recorded accented speech).
