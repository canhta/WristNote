# PRD: WristNote, AI note taker for Apple Watch (v1)

The author's first draft, cut to what still holds. The spec is [issue #1](https://github.com/canhta/WristNote/issues/1), and decisions since the draft live in the [ADRs](adr/). Words are defined in [GLOSSARY.md](../GLOSSARY.md). The full draft is in git history.

## Product

WristNote is a personal, Watch-first AI note taker. The Wearer taps once on the Watch to capture a quick thought, a lecture, or an in-person or standing meeting with many people, and gets back a Note written from their own point of view. Only the Wearer has the app. Other people in the room never install anything or enroll their voice.

Goals:

1. Start with at most one interaction, stop with at most one, and read results on the wrist.
2. High accuracy for English, Vietnamese-accented English, Vietnamese, and English mixed with Vietnamese ([ADR-0010](adr/0010-note-language-follows-the-speech.md)).
3. Low cost: cheap for short memos, mid-tier models for long Recordings.
4. Private by default: no account and no WristNote server ([ADR-0001](adr/0001-no-backend-apple-ai-with-optional-byok.md)).

The Watch comes first; the iPhone is the fallback when the Watch can't do the job: it records by itself (Watch forgotten or flat, a lecture hall or a call where the iPhone sits closer to the speaker) and turns an audio file the Wearer already has into a Note.

Not in v1: a bot that joins online meetings, a live transcript on the Watch, team or shared workspaces, Android, a web app, and translation as a feature.

Success metrics:

| Metric | Target |
|---|---|
| Recordings completed with no lost audio | ≥ 99% |
| Stop to result notification, memo under 2 min | ≤ 30 s (p50) |
| Stop to result notification, 30-min meeting | ≤ 3 min (p50) |
| Commitment recall (Eval) | ≥ 90% |
| Hallucinated Items (Eval) | ≤ 3% |
| Median cost per active Wearer per month | ≤ $2.50 |

## Wearer and scenarios

An individual professional or student with an iPhone and an Apple Watch on iOS 27 and watchOS 27 ([ADR-0002](adr/0002-minimum-ios-watchos-27.md)).

1. Quick memo: raise the wrist, start, speak for 20 seconds, stop. A title, a one-liner and Commitments appear, and Commitments can go to Reminders.
2. Standing or in-person meeting: start, Mark important moments, stop. The Note shows the Wearer's Commitments, the Asks made of them, their Follow-ups, and decisions.
3. Lecture: key points, terms and review questions.
4. No Watch at hand, or the iPhone is closer to the speaker: record on the iPhone with the same Pause, Mark and Stop, kept alive in the background and shown in a Live Activity.
5. An existing recording (Voice Memos, a call app, a file): import it from Files or the Share sheet and get a Note.
6. Question: dictate a question on the Watch ("What did they want from me by Friday?") and get an Answer drawn from that Note.

## What Wearers do most

The primary Wearer is a professional in in-person or standing meetings; students come second. Positioning: **one tap, nothing lost**. There is no usage data yet, so this order comes from the scenarios above and from competitors' App Store complaints ([competitors](research/competitors.md) §3–5); TestFlight observation replaces it. [DESIGN.md](../DESIGN.md) orders every screen by it.

1. **Record** on the Watch. Lost or stuck recordings are the top complaint across Watch note apps.
2. **Know where the Recording is**: recording → sending → making the Note → ready, or failed and safe with Retry.
3. **Read what came out**: Commitments, then Asks, Follow-ups, Decisions.
4. **Get it out**: Reminders, Share with formatting kept.
5. **Check it**: Evidence playback, transcript, correct a word.
6. **Read on the wrist**: title, one-liner and Commitments; full-size targets.
7. **Find and set up**: search, filters, Series, Templates, settings.

## Platform constraints

Checked and cited in [docs/research/](research/).

| # | Finding | Design consequence |
|---|---|---|
| C1 | An app supports one type of extended runtime session (self care, mindfulness, physical therapy, smart alarm); other uses risk App Review rejection. | Recording stays alive with the `audio` background mode and an active audio session. |
| C2 | `audio` is a `UIBackgroundModes` value, not a `WKBackgroundModes` value. | The Watch app declares `UIBackgroundModes: [audio]`. |
| C3 | While recording, background transfers continue; after recording stops, pending uploads may be suspended. | Chunks go to the iPhone with `transferFile` during the Recording. No direct upload from the Watch in v1. |
| C4 | iPhone-to-Watch WatchConnectivity messages need the Watch screen on. | Results return through `transferUserInfo` and a local notification, never `sendMessage`. |
| C5 | The simulator does not support `transferFile(_:metadata:)`. | Transfer is verified on devices. |
| C6 | Controls exist on watchOS 26 and later (Control Center, Smart Stack, the Action button on Ultra). | Recordings start from Controls. |
| C7 | OpenAI's older transcription models shut down on 2027-02-26 ([research](research/openai-audio-models.md)). | Only the current transcription model, named in `ModelConfiguration` ([ADR-0001](adr/0001-no-backend-apple-ai-with-optional-byok.md)). Voices are told apart on the iPhone ([ADR-0014](adr/0014-voices-are-told-apart-on-the-iphone.md)). |
| C8 | OpenAI transcription takes files up to 25 MB, a prompt, keywords and languages; keywords are hints ([research](research/openai-audio-models.md)). | Segments of at most 60 s, `en` and `vi` hints, and Keywords. |

## What changed since the draft

- No backend, no server-side audio and no App Attest: the iPhone calls the Engine directly ([ADR-0001](adr/0001-no-backend-apple-ai-with-optional-byok.md)).
- No voice enrollment, saved voice prints or speaker names in the transcript ([ADR-0014](adr/0014-voices-are-told-apart-on-the-iphone.md)).
- Files are protected until first unlock, not `.complete` ([ADR-0006](adr/0006-file-protection-until-first-unlock.md)).
- Notes sync through iCloud before App Store launch; the Watch gets them from the iPhone ([ADR-0005](adr/0005-icloud-syncs-notes-not-audio-watch-via-iphone.md)).
- Model IDs and prices live only in `ModelConfiguration` ([docs/research/openai-audio-models.md](research/openai-audio-models.md)); the model choice comes from the Eval ([ADR-0008](adr/0008-eval-dev-set-and-golden-set.md), [ADR-0009](adr/0009-eval-methodology.md)).
- Templates shape the summary ([ADR-0012](adr/0012-templates-shape-the-summary-never-the-items.md)).
