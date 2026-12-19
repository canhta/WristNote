# Golden set: sources of real recorded speech

Checked 2026-12-16 against primary sources (licence pages, dataset cards, publisher pages, YouTube's Terms and the video pages themselves). It feeds the public golden set (ADR-0008, ADR-0009). A claim marked **UNVERIFIED** has no primary source yet. This is a summary of what the sources say, not legal advice.

YouTube licences and caption tracks below were read from each watch page's own data on 2026-12-16: the page shows "Creative Commons Attribution license (reuse allowed)" for CC BY, and nothing for the Standard YouTube Licence. Caption tracks marked `asr` are YouTube's auto-captions. Tracks without that mark were uploaded by the channel, which does not prove a human wrote them.

## Sources

- [G1] YouTube Terms of Service, effective 15 December 2023: https://www.youtube.com/static?template=terms&gl=US&hl=en
- [G2] YouTube Help, "Learn about Creative Commons / licence types on YouTube": https://support.google.com/youtube/answer/2797468?hl=en
- [G3] CC BY 4.0 legal code: https://creativecommons.org/licenses/by/4.0/legalcode.en
- [G4] CC BY 3.0 legal code: https://creativecommons.org/licenses/by/3.0/legalcode
- [G5] YODAS2 dataset card (`espnet/yodas2`, now served as `espnet/yodas2.1`): https://huggingface.co/datasets/espnet/yodas2.1
- [G6] YODAS dataset card (`espnet/yodas`, now served as `espnet/yodas1.1`): https://huggingface.co/datasets/espnet/yodas1.1
- [G7] Li et al. 2023, "YODAS: YouTube-Oriented Dataset for Audio and Speech", ASRU 2023: https://arxiv.org/abs/2406.00899
- [G8] ICSI Meeting Corpus, overview, licence and download: https://groups.inf.ed.ac.uk/ami/icsi/ , https://groups.inf.ed.ac.uk/ami/icsi/license.shtml , https://groups.inf.ed.ac.uk/ami/icsi/download/
- [G9] AMI on Hugging Face (`edinburghcstr/ami`, CC BY 4.0): https://huggingface.co/datasets/edinburghcstr/ami (the AMI licence itself is [E15] in eval-methodology.md)
- [G10] NOTSOFAR-1 challenge repository, "Data License": https://github.com/microsoft/NOTSOFAR1-Challenge#data-license ; data: https://huggingface.co/datasets/microsoft/NOTSOFAR
- [G11] Rev speech-datasets (Earnings-21, Earnings-22): https://github.com/revdotcom/speech-datasets
- [G12] VoxPopuli licence table: https://github.com/facebookresearch/voxpopuli#license ; European Parliament legal notice (answers 403 to automated clients): `https://www.europarl.europa.eu/legal-notice/en/`
- [G13] People's Speech dataset card: https://huggingface.co/datasets/MLCommons/peoples_speech
- [G14] CHiME-6 on OpenSLR (SLR150): https://openslr.org/150
- [G15] Mozilla Data Collective listings (Common Voice Spontaneous Speech 6.0, Scripted Speech 28.0): https://datacollective.mozillafoundation.org/datasets ; English spontaneous: https://mozilladatacollective.com/datasets/cmxnwwbq500f707o0fs87uskh
- [G16] VietMed card and paper: https://huggingface.co/datasets/leduckhai/VietMed , https://arxiv.org/abs/2404.05659
- [G17] LSVSC mirror card and paper: https://huggingface.co/datasets/doof-ferb/LSVSC , https://www.mdpi.com/2079-9292/13/5/977
- [G18] GigaSpeech 2 repository and Hugging Face gate terms: https://github.com/SpeechColab/GigaSpeech2 , https://huggingface.co/datasets/speechcolab/gigaspeech2
- [G19] ViMD card: https://huggingface.co/datasets/nguyendv02/ViMD_Dataset
- [G20] Bud500 card (licence tag via the Hub API): https://huggingface.co/datasets/linhtran92/viet_bud500
- [G21] L2-ARCTIC: https://psi.engr.tamu.edu/l2-arctic-corpus/
- [G22] FOSDEM recordings index: https://video.fosdem.org/ ; FAQ: https://fosdem.org/2026/faq/
- [G23] media.ccc.de, About, "Licenses": https://media.ccc.de/about.html
- [G24] Wikimedia Commons, Category:Voice of America videos in Vietnamese: https://commons.wikimedia.org/wiki/Category:Voice_of_America_videos_in_Vietnamese
- [G25] YouTube watch pages checked (licence and caption tracks), listed by id in "Candidate sources" and "Recommended sources": `https://www.youtube.com/watch?v=<id>`
- [G27] ICSI original MRT transcripts with documentation (`doc/overview.txt`, "Participant Approval & Censoring"; `doc/naming.txt` and `doc/seatingchart.txt` for the microphones; `doc/icsi1.spk` for the speakers' first languages): https://groups.inf.ed.ac.uk/ami/ICSICorpusAnnotations/ICSI_original_transcripts.zip
- [G28] CS-YODAS paper and card: https://arxiv.org/abs/2606.11514 , https://huggingface.co/datasets/byan/cs-yodas
- [G29] VietPrism paper: https://arxiv.org/abs/2609.30005
- [G30] AMI Meeting Corpus, meeting types (scenario `ES`/`IS`/`TS`, non-scenario `EN`/`IB`/`IN`): https://groups.inf.ed.ac.uk/ami/corpus/ ; the `edinburghcstr/ami` copy [G9] holds the `EN` meetings with individual headsets (`ihm`), checked 2026-12-16 through its datasets-server `filter` endpoint; none of the `IN` meetings is in it
- [G26] VLSP Corpus User Agreement (found through search; the vlsp.org.vn page itself was not reached): https://docs.google.com/document/d/1TkOrJOXGeDMOILUQ8i5AhZ5kaw-updhx/export?format=pdf

## 1. Licence rule

Only CC0, CC BY (any version) or the public domain. No NC, SA or ND, and no Standard YouTube Licence. On YouTube, only videos whose page says "Creative Commons Attribution license (reuse allowed)". A dataset's own licence counts only if the dataset holds the rights to the audio. A permissive tag on a crawl of other people's audio does not count (VietMed, LSVSC and GigaSpeech 2 below fail on this).

Attribution for every source goes in `Eval/Fixtures/ATTRIBUTION.md`: credit, licence link, and a note of changes.

## 2. YouTube Terms and how audio is fetched

### What the Terms say [G1]

"Permissions and Restrictions" lists what "You are not allowed to" do:

> access, reproduce, download, distribute, transmit, broadcast, display, sell, license, alter, modify or otherwise use any part of the Service or any Content except: (a) as expressly authorized by the Service; or (b) with prior written permission from YouTube and, if applicable, the respective rights holders;

> access the Service using any automated means (such as robots, botnets or scrapers) except (a) in the case of public search engines, in accordance with YouTube's robots.txt file; or (b) with YouTube's prior written permission;

> circumvent, disable, fraudulently engage with, or otherwise interfere with any part of the Service (...), including security-related features or features that (a) prevent or restrict the copying or other use of Content or (b) limit the use of the Service or Content;

The licence uploaders grant other users is also tied to the Service:

> You also grant each other user of the Service a worldwide, non-exclusive, royalty-free license to access your Content through the Service, and to use that Content (...) only as enabled by a feature of the Service (such as video playback or embeds). For clarity, this license does not grant any rights or permissions for a user to make use of your Content independent of the Service.

### What the CC BY choice adds [G2][G3][G4]

YouTube offers two licences: "Standard YouTube license" and "Creative Commons Attribution license". YouTube's help page says that with CC BY "other creators can reuse your work subject to the terms of the CC BY license". The page now links CC BY 4.0. The YODAS card says the videos it crawled were "released under CC BY 3.0" [G5][G6].

CC BY grants a licence "to: reproduce and Share the Licensed Material, in whole or in part; and produce, reproduce, and Share Adapted Material" (4.0 §2(a)(1)). CC BY 3.0 §3 grants the right "to Reproduce the Work, to incorporate the Work into one or more Collections". So the owner's CC BY lets any third party redistribute the audio, cut it and transcribe it, with credit.

### Conclusion

Two separate things govern a CC BY YouTube video. Copyright: the owner's CC BY licence lets us copy, cut and redistribute the audio. Access: YouTube's Terms are a contract with whoever downloads from YouTube, and they forbid downloading except "as expressly authorized by the Service" or with written permission, and forbid "automated means". YouTube has no download feature for CC BY videos that a fetch tool could use. CC BY does not override that contract. The licence's "No downstream restrictions" clause binds licensees passing the work on, not YouTube as the host.

So a fixture gets its audio this way, in order:

1. **A host that permits download, rebuilt by `fetch-real.py`.** Hugging Face dataset files (YODAS2.1, AMI, NOTSOFAR), groups.inf.ed.ac.uk (AMI, ICSI), video.fosdem.org, media.ccc.de, Wikimedia Commons. Pin the URL and record the window in `source.json`, as the dev fixtures already do.
2. **The file from the publisher.** For a CC BY video that only exists on YouTube (FOSSASIA, CNCF, Fedora, GitLab), ask the channel for the original file, or for written permission. The CC BY licence then covers committing it. Keep their reply with the fixture's provenance.
3. **Never `yt-dlp` or another downloader against YouTube.** An Internet Archive `youtube-<id>` mirror exists for a few CC BY videos (for example `youtube-HG38sEwWruI`, a FOSSASIA talk, licence URL CC BY 3.0). None of the videos picked below has one (checked through `https://archive.org/metadata/youtube-<id>`).

CC BY allows the audio to be committed outright. Committing is the simpler path when a fetch would need a whole shard, as YODAS does (§5).

## 3. Consent

We rely on the publisher's choice to publish openly. A CC BY or CC0 release by the corpus owner or by the channel that published the recording is the basis for using it. We do not collect consent from the people heard.

- AMI and ICSI were recorded for research and released by their owners under CC BY 4.0 [G8][E15]. NOTSOFAR is released by Microsoft under CC BY 4.0 [G10].
- ICSI's own documentation (`doc/overview.txt` in the transcripts release [G27]) says: "All participants signed our Meeting Corpus consent form (approved by UC/Berkeley's Committee for Protection of Human Subjects; a copy is on file with the LDC) and were fully aware of our intent to publish these recordings." Speakers could review the transcripts and ask for deletions; names said in the meetings were not removed unless asked. The consent forms of AMI and NOTSOFAR participants were not read: **UNVERIFIED**.
- On YouTube the publisher chose CC BY on the video page. Meetings published by an organisation (GitLab, CNCF, Fedora, OpenInfra, the Wikimedia Foundation) were published on purpose by that organisation.
- YODAS says "We made sure that our dataset only consisted of videos with CC licenses during our downloading" and offers a removal address [G5]. Its ids are not YouTube ids (§5), so neither the publisher nor the licence can be re-checked per video. We rely on YODAS's statement.
- Where no open source exists (Vietnamese and mixed meetings, §4), the only route is recordings made for this repo by people who agree to release them under CC BY or CC0 in writing.

## 4. Candidate sources

Cells name the kinds a source could fill: M meeting, m memo, L lecture or talk; en English, acc Vietnamese-accented English, vi Vietnamese, mix Vietnamese–English.

| Source | Content | Licence | Allowed | Human transcript | Could fill | Source |
|---|---|---|---|---|---|---|
| AMI Meeting Corpus | ~100 h scenario and real English meetings | CC BY 4.0 | **Yes** | Yes | M·en | [E15][G9] |
| ICSI Meeting Corpus | Real research-group meetings | "The ICSI corpus and its annotations are released under the Creative Commons Attribution 4.0 license agreement (also called CC BY 4.0)" | **Yes** | Yes, time-aligned | M·en | [G8] |
| NOTSOFAR-1 (Microsoft) | Real office meetings, single-device far-field | "licensed under the Creative Commons Attribution 4.0 International License (CC BY 4.0)" | **Yes** | Yes | M·en | [G10] |
| YODAS / YODAS2 `vi000` | YouTube CC videos with uploaded Vietnamese subtitles, 780 h | CC BY 4.0 (dataset), CC BY 3.0 (videos) | **Yes**, with vetting (§5) | Uploaded, often not human or not verbatim | L·vi, a few M·vi, rarely mix | [G5][G6][G7] |
| YODAS `en000`–`en005` | YouTube CC videos with uploaded English subtitles | as above | **Yes**, with vetting | as above | L·en, maybe acc | [G6] |
| Common Voice Spontaneous Speech 6.0, English | Spontaneous answers to prompts | CC0-1.0 | **Yes** | Yes (community-transcribed) | m·en, maybe acc | [G15] |
| Common Voice, Vietnamese | Read sentences only (Scripted Speech 28.0); no Vietnamese spontaneous set is listed | CC0-1.0 | Yes, but read speech | Yes | none for golden (transcription only) | [G15] |
| FOSDEM recordings | English talks | "This work is licensed under the Creative Commons Attribution 2.0 Belgium Licence" | **Yes** | **UNVERIFIED**: no subtitles found | L·en | [G22] |
| media.ccc.de | Talks, mostly German and English | "The license displayed in the actual video file applies"; per video, often CC BY 4.0 | **Per video** | Volunteer subtitles exist for some talks; their licence **UNVERIFIED** | L·en | [G23] |
| FOSSASIA Summit (YouTube) | Talks, incl. Vietnamese-language talks (Summit 2024) and Vietnamese speakers in English | CC BY on every video checked | **Yes**; fetch from publisher only (§2) | No: auto-captions only | L·vi, L·mix, L·acc | [G25] |
| GitLab (main channel, YouTube) | Team meetings, group conversations, retrospectives (2018–2020) | CC BY on the six meetings checked | **Yes**; fetch from publisher only | No: auto-captions only | M·en | [G25] |
| GitLab Unfiltered (YouTube) | Internal meetings | Standard Licence on all 8 meetings checked (2019–2025); CC BY on a 2018 chat (`Kf0QOihrxLg`) | **No** for the meetings checked; check each video | No | — | [G25] |
| CNCF TOC meetings (YouTube) | Public technical committee meetings | CC BY on the three checked | **Yes**; fetch from publisher only | No | M·en | [G25] |
| Kubernetes community and SIG meetings (YouTube) | Community meetings | Standard Licence on both checked | **No** | No | — | [G25] |
| Fedora Council (YouTube) | Council meetings | CC BY on both checked | **Yes**; fetch from publisher only | One uploaded English track (`XxIszwc2YWM`), authorship **UNVERIFIED** | M·en | [G25] |
| OpenInfra / OpenStack PTG (YouTube) | Project team gatherings | CC BY on the one checked | **Yes**; fetch from publisher only | No | M·en | [G25] |
| Wikimedia Foundation metrics meetings (YouTube) | Monthly staff meetings | CC BY on the one checked | **Yes**; fetch from publisher only | No | M·en | [G25] |
| Mozilla Weekly Project Meeting (YouTube) | Weekly meeting | Standard Licence on the one checked | **No** | No | — | [G25] |
| Wikimedia Commons, Vietnamese | 7 VOA Vietnamese videos (US government works, public domain), a few others | PD for VOA | **Yes**, few files | Not checked | L·vi (news) | [G24] |
| Python Steering Council, Ubuntu meetings | — | No public CC recordings found | **UNVERIFIED** | — | — | — |
| Earnings-21 / Earnings-22 | Earnings calls | CC BY-SA 4.0 | **No**: SA | Yes | — | [G11] |
| VoxPopuli | European Parliament speeches | Dataset CC0, but the raw data falls under the EP notice: reuse "provided that the entire item is reproduced and the source is acknowledged" | **No**: the whole-item condition is not CC BY | Yes (transcribed subset) | — | [G12] |
| People's Speech | 30,000 h of English from archive.org | `cc-by-clean`/`cc-by-dirty` are CC BY; `*_sa` configs are CC BY-SA | **Yes** for the CC BY configs only | Source transcripts, aligned, cut to short segments | weak for M·en | [G13] |
| CHiME-6 | Dinner-party conversations | "Attribution-ShareAlike 4.0 (CC BY-SA 4.0 International)" | **No**: SA | Yes | — | [G14] |
| VietMed | Vietnamese medical speech, 85% spontaneous | Card says MIT, but the audio was "crawled ... from YouTube under Fair Use Policies" | **No**: no rights to the audio | Yes | — | [G16] |
| LSVSC | 100 h Vietnamese | Mirror tagged CC BY 4.0; paper names no licence and the audio was crawled from "various open sources in the Internet" | **No**: no rights to the audio | Yes (crowd) | — | [G17] |
| GigaSpeech 2 (vi) | YouTube-derived; DEV and TEST "transcribed by professional human annotators" | Gate: "SpeechColab does not own the copyright of the audio files", "only for non-commercial research and educational purposes" | **No** | Yes (DEV/TEST) | — | [G18] |
| ViMD | Provincial news broadcasts | CC BY-NC-ND 4.0 | **No** | Yes | — | [G19] |
| Bud500 | Vietnamese | CC BY-NC-SA 4.0 | **No** | — | — | [G20] |
| VLSP corpora | Vietnamese ASR challenge data | User agreement: research and development only, no redistribution | **No** (agreement found only through search) | Yes | — | [G26] |
| CS-YODAS | Code-switched speech mined from YODAS | Abstract: "a Creative Commons-licensed dataset"; card License section: "CC-BY-NC-4.0" | **No**: NC on the card; transcripts are "automatic transcripts" | No | none: its pairs are Arabic, Mandarin, Czech, French, Hindi, Japanese, Russian with English; no Vietnamese | [G28] |
| VietPrism | Vietnamese and Vietnamese–English code-switched speech, 47% code-switched | No dataset licence stated; audio: "We first collect publicly accessible YouTube videos" | **No**: no rights to the audio | No: "We then adopt LLM Gemini 2.5 Pro to process the enhanced audio for initial transcription" | — | [G29] |
| L2-ARCTIC | Read English by L2 speakers, including Vietnamese | "released under the CC BY-NC 4.0 license" | **No**: NC | Yes | — | [G21] |
| Spotify podcasts | — | Not open | **No** | — | — | — |

### Coverage by cell

| | en | acc | vi | mix |
|---|---|---|---|---|
| meeting | AMI, ICSI, NOTSOFAR (strong) | **gap**: no verified Vietnamese-accented open meeting | **gap** | **gap** |
| memo | Common Voice Spontaneous (CC0, short answers) | Common Voice Spontaneous if accent metadata allows (**UNVERIFIED**) | **gap** | **gap** |
| lecture | FOSDEM, media.ccc.de, YODAS en | FOSSASIA talks by Vietnamese speakers (from publisher) | FOSSASIA Summit 2024 Vietnamese talks (from publisher); YODAS `vi000` after vetting; VOA (PD) | FOSSASIA Vietnamese talks heavy in English tech terms (from publisher) |

Vietnamese and mixed meetings and memos have no open source with a CC0 or CC BY licence. They need recordings made for the repo with written CC BY or CC0 release by every speaker.

## 5. Recommended sources

### YODAS2 (best open route for Vietnamese, with care)

- **Name.** `espnet/yodas2` now redirects (HTTP 307) to `espnet/yodas2.1`, and `espnet/yodas` to `espnet/yodas1.1`. Both carry `license: cc-by-4.0`, are not gated, and were last modified 2026-12-04 [G5][G6].
- **Licence statements.** YODAS2 card: "The original content was released under CC BY 3.0" and "We made sure that our dataset only consisted of videos with CC licenses during our downloading." The paper: "the video content must be accompanied by a Creative Commons license"; its Table 1 lists CC BY 3.0 for every subset [G7]. YouTube's only CC option is CC BY [G2], so "CC licenses" here means CC BY.
- **Manual subset.** YODAS card: "We distinguish manual caption subset and automatic caption subset by the first digit in each shard's name. The first digit is 0 if it contains manual captions, 1 if it contains automatic captions." And: "manual caption only indicates that it is uploaded by users, but not necessarily transcribed by a human." The paper calls them "user-uploaded, (possibly) manually generated subtitles."
- **Shards.** Vietnamese: `vi000` manual (779.854 h), `vi100` and `vi101` automatic. English: `en000`–`en005` manual, `en100`–`en127` automatic [G6]. No mixed-language subset.
- **Layout (YODAS2.1).** `data/<shard>/audio/<n>.tar.gz` (one long WAV per video, `./<audio_id>.wav`, 24 kHz 16-bit mono; `vi000` shard 0 is 1.4 GB), `data/<shard>/text/<n>.json` (a list of `{"audio_id", "text": {"<audio_id>-<idx>-<start_cs>-<end_cs>": "<caption>"}}`, times in centiseconds), `data/<shard>/duration/<n>.txt` (`<audio_id> <seconds>`). `vi000` has 465 text files. URLs: `https://huggingface.co/datasets/espnet/yodas2.1/resolve/main/data/vi000/text/00000000.json`. YODAS1.1 has the same shards cut into utterances at 16 kHz, with `text/<n>.txt` (80 files for `vi000`).
- **datasets-server.** `/splits` returns `default/train`, but `/info` reports `config-info` failed. Use the `resolve` URLs, not the viewer API.
- **Ids are not YouTube ids.** The card says "note this id is not the video_id in Youtube". The first five `vi000` ids (`Yohpfkylv7c`, `Yoiyeuac6DU`, ...) all return 404 or 400 from YouTube's oEmbed. A video's page, licence and author cannot be re-checked, and CC BY credit can only name YODAS and "the original YouTube uploader".
- **Fetching one video.** No index maps an id to a byte offset. A fetch script streams the shard's gzip and stops at the member, which can still read most of 1.4 GB. CC BY allows committing the cut clip instead.
- **Quality of `vi000` "manual" text.** From 60 text files (about 2,900 videos) scanned for this note, three kinds stand out. (a) Translations: Vietnamese subtitles over English or Japanese speech, for example `8qC9YZujHf4` (an English QGIS tutorial) and `2klOP5i6SgE` (an English conversation between a software architect and a Vietnamese 13-year-old). (b) ASR-like text uploaded as manual: no punctuation, wrong numbers, for example `2L0tmjl9Ekc` and `9W1yHqV7zf4` (Vietnamese stock-market livestreams, spontaneous, multi-speaker Q&A). (c) Lyrics, cartoons and "like and subscribe" repeats. No real meeting and no real code-switched talk was found in this sample. Every YODAS item needs a listen and a fresh human transcript before it goes in golden.
- Candidates found (`vi000`, text file in brackets), each still to be listened to: `2L0tmjl9Ekc` [00000013], 3699 s, Vietnamese livestream discussing company results, spontaneous; `9W1yHqV7zf4` [00000041], 4099 s, same genre; `7YW8L3emr2o` [00000034], 3148 s, Vietnamese talk on YouTube Shorts monetisation with English terms (possible lecture·mix); `2klOP5i6SgE` [00000014], 374 s, English speech with Vietnamese translation subtitles (possible accent, needs an English transcript).

### ICSI Meeting Corpus (meeting·en, direct download)

- Licence: "The ICSI corpus and its annotations are released under the Creative Commons Attribution 4.0 license agreement (also called CC BY 4.0)" [G8].
- Audio: headset mix, one WAV per meeting, `https://groups.inf.ed.ac.uk/ami/ICSIsignals/NXT/<meeting>.interaction.wav`. Checked for `Bdb001`: HTTP 200, `audio/x-wav`, 96,701,996 bytes. Meeting ids are listed in the download form (Bdb001, Bed002–Bed017, Bmr001–Bmr029, Bro..., Buw001).
- Transcripts: `https://groups.inf.ed.ac.uk/ami/ICSICorpusAnnotations/ICSI_original_transcripts.zip` (4 MB). Time-aligned per segment, for example `<Segment StartTime="0.056" EndTime="1.861" Participant="me011">` in `transcripts/Bdb001.mrt`. NXT versions: `ICSI_core_NXT.zip` and `ICSI_plus_NXT.zip`.
- ICSI action-item annotations (SRI) remain separate, licence **UNVERIFIED** (eval-methodology.md §6).

### AMI and NOTSOFAR (meeting·en)

- AMI: already used by `fetch-real.py` through `edinburghcstr/ami` (CC BY 4.0) [G9]. The groups.inf.ed.ac.uk mirror returned HTTP 503 on 2026-12-16.
- NOTSOFAR-1: CC BY 4.0 [G10]; data on `microsoft/NOTSOFAR`. The Hub card has no licence field; the licence comes from the challenge repository. Its meetings are by recruited participants, labelled by condition (for example `#NaturalMeeting`).

### Common Voice Spontaneous Speech 6.0, English (memo·en)

- Listing: "Common Voice Spontaneous Speech 6.0 - English", "A collection of spontaneous responses to questions in English", licence "Creative Commons Zero v1.0 Universal (CC0-1.0)", 567,673,279 bytes, `common-voice-spontaneous-speech-6-0-engl-8b5624d1.tar.gz` [G15].
- The Data Collective search for Vietnamese returns only "Scripted Speech 28.0 - Vietnamese": no Vietnamese spontaneous set.
- Whether download needs an account or extra terms, and whether accent metadata names Vietnamese: **UNVERIFIED**.

### FOSSASIA Summit (lecture·vi, lecture·mix, lecture·accent; from the publisher)

All CC BY on the watch page, all with auto-captions only, none mirrored on the Internet Archive. Fetch only with files or written permission from FOSSASIA (§2). Transcripts must be written by us.

| Video id | Title (speaker) | Length | Language | Cell |
|---|---|---|---|---|
| `1GAnyjaNdSg` | Đảm bảo Postgres vận hành liên tục với Patroni (Bo Tran), Summit 2024 | 18:00 | vi captions | L·vi / L·mix |
| `0LkY5DVsans` | Hành trình khai phá dữ liệu cùng PostgreSQL (Phạm Quang Minh), Summit 2024 | 22:38 | vi captions | L·vi / L·mix |
| `uVoEMKmg_HA` | Lưu ý về Open Licensing trong Open Source & Open Tech (Trương Anh Tuấn), Summit 2024 | 16:29 | vi captions | L·vi / L·mix |
| `V41AwijiNHE` | Automated infrastructure's journal using checkmk & netbox (Nguyễn Văn Thao), Summit 2024 | 18:09 | vi captions | L·mix |
| `Ft7nyU1Ph3I` | Giới thiệu về NetNam (Nguyen Minh Duc), Summit 2024 | 2:48 | vi captions | L·vi (short) |
| `CPb9GnchL_0` | The FOSS ecosystem and business development in Vietnam (Anh Tuan Truong), 2016 | 26:04 | vi captions despite English title | L·vi or L·mix (listen) |
| `5nEwGTrH2f0` | Building CD Pipelines in Multi-Cloud & Multi-Tenancy (Khanh Tran), Summit 2024 | 28:10 | en | L·acc (speaker's L1 **UNVERIFIED**) |
| `CfSKEX1R7oY` | Browser Automation at Scale in Kubernetes (Viet Nguyen Duc), Summit 2025 | 18:43 | en | L·acc (L1 **UNVERIFIED**) |
| `eNsKctsUlyI` | Are You Killing Mr. Jenkins? (Quang Nguyen), Summit 2017 | 26:04 | en | L·acc (L1 **UNVERIFIED**) |
| `bDRIEZa3MdE` | 10 Years Building an Open Source Community in Asia (Hong Phuc Dang), 2019 | 42:46 | en | L·acc |
| `5U0SlcRkHM4` | How FOSSASIA Scales Up and What Comes Next (Hong Phuc Dang), 2018 | 8:40 | en | L·acc |

### English meetings on YouTube with CC BY (from the publisher)

All checked 2026-12-16; captions are auto unless stated.

| Video id | Channel | Title | Length |
|---|---|---|---|
| `5DSN14BZTSA` | GitLab | 20180822 Plan team - Weekly meeting | 28:41 |
| `z3IEirsgKVw` | GitLab | Ops Backend Group Conversation Oct. 24th | 25:36 |
| `xCNLXW3BVX8` | GitLab | Configure Team Group Conversation Nov. 2nd | 13:19 |
| `TtMkJ5KA-BE` | GitLab | GitLab Retrospective 12.1 | 23:56 |
| `L_wR8986eS8` | GitLab | GitLab 11.7 Retrospective - Secure | 27:11 |
| `jskAZAqhuAA` | GitLab | GitLab Core Team meeting - July 2020 | 44:22 |
| `HY_fuf-tXQ8`, `mt0Pfd_ocvI`, `AmFEBMKOT6I` | CNCF | CNCF TOC meetings (16 Jun 2026, 2 Jun 2026, 2019-10-01) | 55–59 min |
| `5eOFeeJSD3Q` | Fedora Project | Fedora Council Meeting 2024-09-11 | 44:43 |
| `XxIszwc2YWM` | Fedora Project | Council Video Meeting: 2026 Strategy Summit (uploaded `en` track besides auto) | 1:00:53 |
| `Mb8s4sIEVNQ` | OpenInfra Foundation | OpenStack Ops PTG Session Recording - October 2026 | 1:54:21 |
| `fZ7voHFIhRQ` | Wikimedia Foundation | Metrics and activities meeting - August 2017 | 58:32 |

GitLab states no default video licence in the handbook pages reached (`handbook.gitlab.com/handbook/marketing/marketing-operations/youtube/`; two other handbook pages returned 403): **UNVERIFIED**. Recent GitLab Unfiltered meetings checked are Standard Licence: `lBVtvOpU80Q`, `WvpFYFMvPMk`, "[REC] Key Meeting - Engineering (Public Stream)" (2021-02-18), `SnfuKeulY60`, `k8K6wQLxooU`, `kMtddGTWO1Q`, `6v3jDErYy88`, `X33mR_1GL9s`. Licence is per video: check each one.

### Hosts with direct download for English talks

- FOSDEM: video.fosdem.org states "This work is licensed under the Creative Commons Attribution 2.0 Belgium Licence" [G22]. The fosdem.org 2026 site footer says CC BY 4.0, but that covers the site; the recordings statement is the one on video.fosdem.org.
- media.ccc.de: licence per file ("The license displayed in the actual video file applies"); downloads include "subtitles (SRT/WebVTT)" [G23]. Check each talk's intro or outro or metadata.

## 6. What the golden set uses

Built 2026-12-16 for #9 and grown for #93. Counts by cell are in `Eval/Fixtures/golden/README.md`, credit and windows in `Eval/Fixtures/ATTRIBUTION.md`.

### ICSI (133 fixtures: 10 meetings, 123 memo-like clips, English)

- The meetings are "regular weekly meetings of various ICSI working teams" that "would have occurred anyway" [G27]: the closest open match to a real dev-team meeting. Windows were chosen where the transcript holds plans, requests and decisions (scheduling, who does what next), mostly 7 to 11 minutes, one of 30 minutes.
- Memo-like clips are one participant's stretch of half a minute to two and a half minutes (a status update or plan), from that participant's own headset channel (`SPH/<meeting>/<channel>.sph`, channel from the MRT `Participants` list), silent outside their segments. No memo window overlaps another fixture's window in the same meeting. The first rounds took no memo from a meeting used for a meeting window; the second round of #93 took some from outside those windows, because the supply of first-person plans was short.
- Far-mic windows use one Crown PZM desktop microphone (Mic `c2` in the MRT channel list [G27]): `chanE` in Bro007, `chanA` in Btr002, whose `chanE` is a mock-PDA element.
- Many speakers are non-native (German, Spanish, French, Norwegian, Malayalam first languages, per `icsi1.spk` [G27]). None is Vietnamese, so they are tagged `en`, not `accent`.
- The SPH channels are shorten-compressed; ffmpeg decodes a whole file but fails when asked to seek into one, so `fetch-real.py` decodes first and cuts after.

### YODAS2 `vi000` (5 fixtures: Vietnamese and mixed)

- All 465 caption files of `vi000` (manual shard) were scanned for videos of 300 words or more, ranked by punctuation, Vietnamese letters, English words and work vocabulary. Most "manual" captions are machine output (no punctuation, nonsense phrases such as words misheard as names), translations over foreign speech (French lectures, Japanese games, English tutorials) or song lyrics. Of the agent-listed candidates, `2L0tmjl9Ekc`, `7YW8L3emr2o` and `9W1yHqV7zf4` are machine captions, so they were dropped.
- Two videos have captions a person clearly wrote, in the speech's own language:
  - `ltgd-OVucHM` (text `00000084`, 64 min): a voter meeting of residential group 2, Nghĩa Đô ward, Hà Nội, in 2016, reviewing nominees for the ward People's Council and the 14th National Assembly. Captions carry speaker labels ("Chủ tọa:", "Cử tri:"), notes in brackets and some ellipses where words were left out; the uploader cut one nominee's statement, noting that he did not want it commented on. Used: the voting part as a meeting (decisions, a five-person counting team, the results), and one nominee's statement as a memo-like clip.
  - `y_RjIcIvAHI` (text `00000131`, 17.6 min): Hà Viết Blog, a Vietnamese data analyst in Vancouver on her daily work, in Vietnamese with many English terms, with glosses in brackets. Used: two memo-like clips and a lecture window, none overlapping.
- These captions were not checked against the audio by listening, and no speech recogniser was run on them: macOS has no Vietnamese `SpeechTranscriber`, and the older recogniser needs a permission prompt that a command-line build cannot answer. Their timing matches the speech, and the reviewer of each gold Note is asked to flag lines that are not what was said.

### AMI meetings (117 memo-like clips, English), added for #93

- #93 grew the set for Commitment recall, which only memo-like clips measure (meetings have no Wearer, so their Items are Follow-ups). ICSI's research meetings hold few first-person commitments: a scan of all 75 MRT transcripts for one speaker's 60–150 s stretch with three or more phrases such as "I'll", "I'm gonna", "I need to" found 76 windows, and reading them left about 22 with real ones.
- AMI's `EN20xx` meetings are real meetings of Edinburgh research groups (not the role-played design scenario), full of plans like "I'll send that out today or tomorrow" [G30]. Same licence as AMI dev ([E15], [G9]); fetched from Hugging Face. Golden uses no meeting from a series dev uses (ES2004, IS1009, TS3003).
- Windows were found by searching the `edinburghcstr/ami` copy for one participant's stretches with several first-person plans, then read in full; a window keeps only that participant's utterances, as an ICSI memo keeps one headset.
- AMI publishes no recording dates, so `recordedAt` is approximate (2005-06-01, `Europe/London`) and no Item has a `due` day.
- Second round of #93 (2026-12-19), from 99 to 341 Commitments for a 10-point MDE. Every remaining ICSI window with first-person plans was read again (single-hit windows included) and 90 more memo-like clips kept; then AMI.
- The Hugging Face copy serves a meeting's rows only through its `filter` endpoint, whose index is partial: of the AMI meetings, only about 70 return rows (EN2001–EN2009 in part, ES2002–ES2008, ES2011, IB4001–IB4004, IB4010, IB4011, IS1008, TS3004, and the test split); ES2009–ES2016, the IN meetings, IB4005 and most IS and TS meetings return none, so they are not used. The real meetings it serves (`EN`, and `IB`, real IDIAP meetings about an office move and a film club) gave 66 more clips.
- That was not enough, so the design-scenario meetings (`ES`, `IS`, `TS`) were added: four people role-play a team designing a remote control, but the speech is unscripted, and the project manager's openings and closings hold real-sounding plans ("I'll send you the minutes", "I'll speak to the management") [G30]. 29 clips come from them. A scenario plan is often a meeting routine (minutes, presentations); Items there were kept only when the speaker takes on a task beyond the meeting itself.
- Hedged plans ("I'll probably", "I'll try") stay Commitments, as the first review accepted; conditional offers ("if you send me one, I can") were left out or put in `forbidden` as hypothetical.

### Dropped

- FOSSASIA, GitLab, CNCF, Fedora, OpenInfra and Wikimedia videos: CC BY, but only on YouTube (no download allowed) and with machine captions only, so no human transcript.
- Common Voice Spontaneous Speech: short answers to prompts, with none of the plans or decisions a memo needs; download terms **UNVERIFIED**.
- Vietnamese-accented English: no open source with a human transcript (L2-ARCTIC is NC).
- A mixed Vietnamese–English meeting: none found in any source above. Rechecked for #93 on 2026-12-16: the two newer code-switching corpora found, CS-YODAS and VietPrism, fail the licence rule and have machine transcripts [G28][G29]; no new source of Vietnamese-accented English was found.

