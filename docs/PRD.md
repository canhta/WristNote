# PRD: WristNote, AI note taker for Apple Watch (v1)

> Draft v0, pasted by the author as a starting point for discussion. Facts in §3 and §11 are unverified.

## 0. How to use this PRD (for the implementing agent)
- Build in milestone order (§12). Do not start M(n+1) until every acceptance criterion of M(n) passes.
- M0 spikes come first. They can change the architecture; report their results before building anything else.
- Never hardcode model IDs or prices. Everything lives in server/config/models.ts and is overridable through env vars.
- Hard "do not" list:
  - Do not use WKExtendedRuntimeSession for recording.
  - Do not use any deprecated OpenAI transcription model (whisper-1, gpt-4o-*-transcribe*).
  - Do not put the OpenAI API key in the app.
  - Do not test transferFile in the Simulator.
  - Do not store audio on the server.
- Definition of done for every task: builds cleanly, has unit tests where logic exists, runs on a physical device for any Watch/WatchConnectivity code, and comes with a short report: what changed, how it was verified, open issues.
- When a spec is ambiguous: pick the simplest option consistent with §1 goals, record the decision in DECISIONS.md, and continue.

## 1. Product summary
WristNote is a personal, Watch-first AI note taker. The user taps once on the Watch to capture anything: a quick thought, a lecture, or an in-person or standing meeting with many people. They get back a note written from their own point of view. Only the user has the app; other people in the room are never asked to install anything or enroll their voice.

Goals
1. Capture with at most 1 interaction, stop with at most 1, and read results on the wrist.
2. High accuracy for English, including Vietnamese-accented English and English mixed with Vietnamese.
3. Balanced cost: cheap for short memos, mid-tier for long recordings, premium models only on demand.
4. Private by default: local-first, and no audio retained on the server.

Non-goals (v1): joining online meetings with a bot, live transcription, team or shared workspaces, Android, a web app, or translation as a product feature.

Success metrics
| Metric | Target |
|---|---|
| Recording completion rate (no data loss) | ≥ 99% |
| Stop → result notification, memo < 2 min | ≤ 30 s (p50) |
| Stop → result notification, 30-min meeting | ≤ 3 min (p50) |
| Commitment recall (eval set) | ≥ 90% |
| Hallucinated items (eval set) | ≤ 3% |
| Median cost per active user per month | ≤ $2.5 |

## 2. User and scope
User: an individual professional or student with an iPhone and an Apple Watch (Series 9 or later preferred) running iOS 26 and watchOS 26.

Core scenarios
1. Quick memo: raise wrist, start recording, speak for 20 seconds, stop. A title, a one-liner and tasks appear, and tasks can go to Reminders.
2. Standing or in-person meeting: start recording, Mark important moments, stop. The note shows: what I committed to, what was asked of me, my follow-ups, and decisions.
3. Lecture: key points, terms, and review questions.
4. Ask: dictate a question on the Watch ("What did they want from me by Friday?") and get an answer drawn from that note.

In scope (v1): a Watch app, an iPhone companion app, and a stateless backend.
Out of scope (v1): direct upload from the Watch (v1.1); APNs push (v1 returns results on the same request); iCloud sync and a Mac app.

## 3. Platform constraints (research findings; these drive the design)
| # | Finding | Design consequence |
|---|---|---|
| C1 | Each app can support a single type of extended runtime session (self care, mindfulness, physical therapy, smart alarm); other uses risk App Review rejection. | Keep recording alive only with the audio background mode plus an active AVAudioSession. Validate wrist-down in S1. |
| C2 | Audio background mode is UIBackgroundModes = audio (not a valid WKBackgroundModes value). | Watch Info.plist: UIBackgroundModes: [audio]. |
| C3 | While recording is active, uploads continue in the background; once recording stops, pending uploads appear to be suspended. | WatchConnectivity transferFile per chunk during recording. No direct upload in v1. |
| C4 | WCSession messages iPhone→Watch are blocked if the Watch screen is off. | Return results via transferUserInfo + iPhone local notification mirrored to Watch. Never sendMessage for results. |
| C5 | Simulator doesn't support transferFile(_:metadata:). | All transfer tests on physical devices. |
| C6 | On Series 11, Voice Isolation keeps voices clear but lowers background sounds. | Others may be attenuated, wearer boosted; helps me/others. Measure in S2. |
| C7 | Controls available on watchOS 26 (Control Center, Smart Stack, Action button on Ultra). | Start recording from Controls; min target watchOS 26. |
| C8 | whisper-1, gpt-4o-transcribe, gpt-4o-mini-transcribe, gpt-4o-transcribe-diarize and /v1/audio/translations shut down Feb 26, 2027. | Use gpt-transcribe only. Speaker separation from our own on-device pipeline. |
| C9 | Files up to 25 MB; gpt-transcribe accepts prompt, keywords, languages. Keywords are hints; evaluate for unspoken-term injection. | Segments ≤ 60 s. languages ["en","vi"], profile vocabulary as keywords, previous segment text as prompt. |
| C10 | Only GPT-6.3 Astra supports audio understanding in the Responses API; ≤ 20 min per recording; 1,200 input tokens/min. | Astra only for on-demand escalation on clips ≤ 2 min. |

## 4. Architecture
```
Watch (record, chunk, Mark)
  ── transferFile(chunk_i, meta) ──▶ iPhone (reassemble, VAD, me/others tagging, store)
      ── POST /v1/notes/process (m4a + segments.json) ──▶ Backend (stateless)
            ├─ ffmpeg: cut segments
            ├─ gpt-transcribe (parallel, ≤4 concurrent)
            ├─ extraction model (route-based)
            └─ returns NoteResult JSON
iPhone ◀── NoteResult ── (SwiftData, local notification, transferUserInfo → Watch)
```
Stack: Swift 6, SwiftUI, SwiftData, AVFoundation, WatchConnectivity, AppIntents/WidgetKit (Controls), EventKit, UserNotifications. Backend: TypeScript, Node 22, Fastify, openai SDK, ffmpeg, container with request timeout ≥ 10 min. Auth: App Attest assertion → short-lived device token; rate limit and monthly minute budget per device.

Repo layout:
```
/apps/WristNote.xcodeproj   (WristNote iOS, WristNote Watch App, WristNoteControls)
/packages/Core              (Swift package: models, Codable schemas, VAD, formatting)
/server                     (src/, config/models.ts, prompts/, tests/)
/eval                       (fixtures/*.m4a + gold/*.json, run_eval.ts, report.md)
DECISIONS.md, README.md
```

## 5. Watch app spec
Recording engine
- AVAudioEngine input tap → AVAudioFile. Rotate files every 30 s with no gap.
- AAC, mono, 16 kHz, 32 kbps.
- AVAudioSession category .record, mode from config (default .default; S2 decides on .measurement).
- Interruption/route change: close chunk, warning haptic, try to resume; on failure finalize with isPartial = true.
- Battery < 10%: finalize automatically and notify.

Chunk transfer
- After rotating: transferFile(url, metadata: {noteId, seq, startMs, durMs, isFinal, mode}).
- Delete chunk only after session(_:didFinish:error:) reports success.
- Marks via transferUserInfo({noteId, marks:[ms]}).

Screens
| Screen | Content |
|---|---|
| Home | Large Record button (default Auto), 3 most recent notes, Ask |
| Recording p1 | Timer, red dot, Stop (bottom half), ★ Mark |
| Recording p2 | Pause/Resume, mode label |
| After stop | 3 s Undo, then "Syncing x/y → Processing → Ready" |
| Note detail (vertical pages) | 1) My commitments 2) Asked of me 3) Follow-ups 4) Decisions/Key points 5) Summary 6) Actions (Reminders, Ask, Delete) |
| Ask | Dictation input, text answer |

Wrist rules: show wristText (≤ 8 words); tap expands. Each item has ▶ to play evidence audio at t, if audio still on device.

Controls: StartMemo, StartMeeting, StartLecture, ToggleRecording — AppIntents opening the app recording in that mode.

Double Tap (.handGestureShortcut(.primaryAction)), per context:
| Context | Default | Options |
|---|---|---|
| Recording | Mark | Stop, Pause/Resume, Off |
| Result notification | Open note | Add tasks to Reminders, Off |
| Note detail | Next page | Off |
Exactly one view per screen, from settings synced from iPhone. If Stop is assigned, 3 s Undo is mandatory.

Haptics: start .start, stop .stop, Mark .click, interruption .failure.

## 6. iPhone app spec
Screens
- Notes list grouped by day, search across transcripts.
- Note detail: NoteResult sections + Transcript tab with Me / Others / Unsure labels; tap plays; long-press corrects label.
- Settings: profile (name, role, vocabulary), gesture mapping, audio retention (delete after processing / 7 days / keep), mic mode, monthly usage meter.

Onboarding
1. Mic and notification permissions.
2. Voice enrollment: read one ~10 s sentence on the Watch; store median and p90 RMS (dBFS) as "me" calibration.
3. Optional Calendar and Reminders.

Processing pipeline on iPhone
1. Reassemble chunks by seq (idempotent on (noteId, seq)) into note.m4a.
2. VAD: RMS every 50 ms; ≥ 600 ms silence below adaptive threshold ends an utterance.
3. Merge consecutive same-label utterances into segments up to 60 s.
4. Label: me if median RMS ≥ calibrated me median − 4 dB and > 60% voiced; others if ≥ 8 dB below; else unsure. S2 tunes.
5. Drop silence > 2 s from upload; keep offsetMap.
6. Calendar: if startedAt overlaps an EventKit event, attach title and attendees.
7. Upload POST /v1/notes/process via background URLSession; on response store, notify, transferUserInfo to Watch.
8. Offline: queue and retry with backoff.

Reminders: EKReminder per selected item, due date if present, note link in notes.

## 7. Backend and AI pipeline
Routing: auto → memo if ≤ 120 s; else meeting if others > 15% of voiced time; else lecture.

Step 1 transcription: per segment gpt-transcribe with languages ["en","vi"]; keywords = profile vocabulary + attendee names + learned corrections (max 50, no <, >, newlines); prompt = last 200 chars of previous segment + context line. ≤ 4 concurrent, 2 retries with jitter.

Step 2 extraction: Responses API, structured output (NoteResult).
| Route | Default model | Env |
|---|---|---|
| memo | gpt-6-luna, reasoning none | MODEL_MEMO |
| meeting / lecture | gpt-6-luna, reasoning none | MODEL_LONG |
| escalation | gpt-6.3-astra | MODEL_AUDIO |
Input: labeled transcript `[seg_id|mm:ss|ME/OTHERS/UNSURE] text`, marks, profile, calendar.

Step 3 validation: JSON schema; drop items with nonexistent segmentIds; truncate wristText to 8 words; map timestamps through offsetMap.

On-demand: /ask (transcript + question → gpt-5.4-mini, ≤ 60 words, evidence ids); /escalate (unsure item, ±10 s clip ≤ 2 min → MODEL_AUDIO → me|others|unknown + reason); /regenerate (same transcript, different mode/profile; never re-transcribes).

## 8. Data model and API contracts
```swift
@Model class Note { id: UUID; createdAt: Date; mode: NoteMode; durationMs: Int; isPartial: Bool
  status: NoteStatus /* recording, syncing, queued, processing, ready, failed */
  audioURL: URL?; segments: [Segment]; result: NoteResult?; calendarEventId: String? }
struct Segment: Codable { id: String; startMs: Int; endMs: Int; label: SpeakerLabel /* me, others, unsure */; text: String? }
enum NoteMode: String, Codable { auto, memo, meeting, lecture }
```
POST /v1/notes/process (multipart): `audio` m4a with silence removed; `meta` JSON:
```json
{ "noteId":"uuid", "mode":"auto", "locale":"en",
  "segments":[{"id":"s1","startMs":0,"endMs":14200,"label":"me"}],
  "marksMs":[192000], "profile":{"name":"Huy","role":"PM","vocabulary":["Jira","WorkVerity"]},
  "calendar":{"title":"Design sync","attendees":["Minh","Lan"]}, "learnedTerms":["Huy"] }
```
NoteResult:
```json
{ "type":"memo|meeting|lecture", "title":"≤60 chars", "oneLiner":"≤140 chars",
  "myCommitments":[Item], "askedOfMe":[Item], "followUps":[Item], "decisions":[Item],
  "keyPoints":[Item], "tasks":[Item], "flagged":[{"markMs":0,"summary":"","evidence":Evidence}],
  "openQuestions":[Item], "peopleMentioned":["Minh"],
  "segmentsText":[{"id":"s1","text":"..."}],
  "usage":{"audioSeconds":0,"models":{"gpt-transcribe":0,"gpt-6.2-sol":{"in":0,"out":0}}} }
Item = { "text":"full sentence", "wristText":"≤8 words", "owner":"me|others|<name>|unknown",
         "due":"ISO-8601|null", "confidence":0.0-1.0, "evidence":Evidence }
Evidence = { "segmentIds":["s1"], "tMs":192000 }
```
Errors: 413 over budget, 422 schema failure after one retry, 429, 5xx. Client shows Retry.

## 9. Prompts (server/prompts/*.md, versioned)
extract.system.md:
```
You turn a personal recording into a note for ONE user: {profile.name} ({profile.role}).
Input lines: [segment_id|mm:ss|SPEAKER] text. SPEAKER is ME (the user), OTHERS, or UNSURE (acoustic guess, may be wrong).
Rules:
1. Write from the user's point of view. Prioritize: myCommitments, askedOfMe, followUps, decisions.
2. Only include items explicitly supported by the transcript. Every item must cite segmentIds. If unsure who said it, owner="unknown" and confidence ≤0.5. Never invent names, dates, or numbers.
3. Resolve relative dates against recordedAt={recordedAt} in timezone {tz}; if ambiguous, due=null.
4. wristText ≤8 words, imperative or noun phrase, no filler. text = one full sentence.
5. Marked moments {marks} are high priority: one flagged entry per mark summarizing ±20s.
6. type: memo for a single speaker under 2 min; lecture for one dominant OTHERS speaker teaching; else meeting.
7. Output English. Keep proper nouns as spoken; the transcript may mix Vietnamese.
```
ask.system.md: "Answer only from the transcript. If it is not there, say so. 60 words or fewer. Return evidence segmentIds."
escalate.system.md: "Listen to the clip. The wearer's voice is closest to the microphone. Did the wearer say the quoted sentence? Return me | others | unknown and a reason of 15 words or fewer."

## 10. Privacy and security
- Server stateless; audio/transcripts only in memory/temp, deleted at end of request; logs contain IDs, durations, usage, never content.
- Review OpenAI data retention; apply zero data retention if eligible.
- Device: SwiftData with file protection .complete; audio retention per user setting (default 7 days).
- Consent: first meeting-classified recording shows one-time "Let people know you're recording." sheet.
- OpenAI key only on server; App Attest–backed device tokens.

## 11. Cost model and budget guards
| Model | Price |
|---|---|
| gpt-transcribe | $0.0045 / min |
| GPT-5.4 mini | $0.75 in / $4.50 out per 1M |
| GPT-6.2 Sol | $2 in / $10 out per 1M |
| GPT-6.3 Astra | $8 in / $0.40 cached / $40 out per 1M |

Estimates: memo 1 min ≈ $0.006; meeting 30 min ≈ $0.12 transcription + $0.04 extraction; escalation 2 min ≈ $0.02.
Guards: 600 min/device/month default; warn at 80%; 413 at 100%. Every response includes usage for the meter.

## 12. Milestones and acceptance criteria
M0 spikes:
| Spike | Pass criteria |
|---|---|
| S1 wrist-down | 15 & 45 min, screen off, Series 9/10/11. Zero gaps > 1 s. Battery drain reported. |
| S2 mic mode + me/others | 5 real meetings, .default vs .measurement. ≥ 85% me accuracy (unsure allowed). Thresholds reported. |
| S3 chunk transfer | 100 chunks, phone out of range 5 min then back. 100% delivered, in order, no duplicates. |
| S4 model eval | ≥ 10 memos, ≥ 10 meetings with gold JSON. Compare MODEL_LONG candidates. Recall, hallucination, cost. Cheapest meeting §1 targets. |

- M1 capture: rotation, Mark, Pause, Undo, interruptions; iPhone reassembles and plays. Accept: S1 & S3 on device; partial note survives app kill.
- M2 process memo: /process memo route; iPhone note, mirrored notification, Watch detail. Accept: stop→notification ≤ 30 s p50 over 20 runs; schema valid 100%.
- M3 meetings: VAD, segmentation, labels, offsetMap, calendar, meeting/lecture routes, Reminders. Accept: S4 targets; evidence ▶ within ±2 s.
- M4 wrist UX: Controls, gesture mapping, haptics, status states. Accept: touch-only works; Double Tap on supported; Series 8 fine.
- M5 Ask, Escalate, Regenerate, learned vocabulary. Accept: Ask ≤ 5 s p50; correction feeds learnedTerms on next note.
- M6 hardening: privacy settings, budget guards, offline queue, App Attest, TestFlight. Accept: no content in server logs (tested); 413 path end to end.

## 13. Risks and open questions
1. Wrist-down suspension (C1): if S1 fails, "Phone mic mode" — Watch as remote, iPhone records.
2. Me/others accuracy (C6): if S2 below target, auto-escalate unsure segments containing commitments, cap 3/note.
3. gpt-transcribe billing granularity: if short segments round up, merge to ≥ 30 s.
4. Keyword over-injection (C9): A/B in S4.
5. Free tier on-device SpeechAnalyzer instead of gpt-transcribe? Decide after S4.
