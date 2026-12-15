# Architecture

This is the map of WristNote's code: where things live, how a Recording becomes a Note, and which decision records explain why. The exact meaning of every capitalised term is in [GLOSSARY.md](../GLOSSARY.md). The product spec is issue [#1](https://github.com/canhta/WristNote/issues/1).

## Constraints that shape everything

- All Swift, iOS 27 and watchOS 27 minimum ([ADR-0002](adr/0002-minimum-ios-watchos-27.md)).
- No backend and no accounts. The iPhone calls the Engine directly ([ADR-0001](adr/0001-no-backend-apple-ai-with-optional-byok.md)).
- The Watch records; the iPhone does all processing. The Watch gets Notes from the iPhone, never from iCloud ([ADR-0005](adr/0005-icloud-syncs-notes-not-audio-watch-via-iphone.md)).
- A Recording must never be lost. Audio is deleted on the Watch only after the iPhone acknowledges it.

## Layout

```
project.yml              XcodeGen spec; the .xcodeproj is generated
Apps/iOS                 iPhone screens and wiring
Apps/Watch               Watch screens and wiring
Apps/Shared              App Intents shared by the Watch app and the widgets
Apps/Widgets             Controls and the complication
Packages/WristKit        all logic, one module per seam
Eval/                    macOS CLI that scores Engines against fixtures
docs/adr/                architecture decision records
docs/research/           cited research behind the decisions
```

The app targets stay thin. Anything that can be tested without a screen lives in `Packages/WristKit`:

| Module | Depends on | Responsibility |
|---|---|---|
| NoteKit | none | Domain types: Note, Recording, Item, Segment, Series, Rule, Profile, Mode, NoteStatus, audio retention, usage, logging rules |
| CaptureKit | NoteKit, TransferKit | Watch recording: microphone source, 30 s Chunk rotation, the open Chunk as PCM, start sounds, recording alerts |
| TransferKit | NoteKit | Chunk transfer Watch → iPhone, receipts, the iPhone's Chunk inbox and reassembly, user-info messages both ways |
| EngineKit | NoteKit | The `Engine` protocol, the OpenAI Engine, prompts, the Note and Answer schemas, the single model configuration, Keychain key storage |
| DestinationKit | NoteKit | The `Destination` protocol, Reminders, share text, Shortcuts queries, the Note-ready notification |
| PipelineKit | all of the above | The iPhone pipeline, Segmenter, calendar context and Series, Question answering, delivery to the Watch |

## From the wrist to a Note and back

```mermaid
sequenceDiagram
  participant W as Watch (CaptureKit)
  participant T as TransferKit
  participant P as iPhone pipeline (PipelineKit)
  participant E as Engine (EngineKit)
  participant D as Destinations
  W->>W: record, closing a Chunk every 30 s (PCM to AAC)
  W->>T: transferFile(Chunk + metadata)
  T->>P: Chunk stored in the inbox
  P-->>W: receipt, then the Watch deletes the Chunk
  Note over W: Stop (3 s Undo)
  P->>P: reassemble, split into Segments, drop long silences
  P->>E: audio + context (Profile, Keywords, calendar event, Marks)
  E-->>P: draft Note with usage
  P->>P: validate Evidence, map times, resolve Mode, assign Series, store
  P-->>W: transferUserInfo + local notification
  P->>D: Rules choose Destinations, delivery status recorded
```

### Capture on the Watch

- Recording stays alive through the `audio` background mode and an active audio session. `WKExtendedRuntimeSession` is not used (App Review).
- Audio is written in Chunks: AAC, mono, 16 kHz, about 32 kbps, rotated every 30 s with no gap (`ChunkFormat`). While a Chunk is open it is written as 16-bit PCM in a CAF file, so a killed app loses nothing; it is encoded to AAC when it closes ([ADR-0007](adr/0007-open-chunk-is-pcm-until-it-closes.md)).
- Pause, resume and resuming after an interruption stay in the same Recording. Marks are millisecond offsets from the start, carried with the Chunks' metadata.
- A Recording starts from the app, a Control, the complication or the Action button, all through the App Intents in `Apps/Shared` ([research](research/watchos-controls.md)).

### Transfer

- Chunks travel by WatchConnectivity file transfer while the Recording is still going. A Chunk is deleted on the Watch only after the iPhone has stored it and acknowledged it.
- The iPhone's inbox is idempotent on (Note ID, sequence) and accepts Chunks out of order and more than once. If a Chunk before the final one never arrives within the sync timeout, the Note is finished as partial, and made again if the missing Chunk turns up later.
- Results go back to the Watch with `transferUserInfo` plus a local notification. `sendMessage` is not used.

### The pipeline on the iPhone

`NotePipeline` takes Chunks in and keeps the Note's status current: recording → syncing → queued → processing → ready or failed. Partial is a flag, not a status. Once a Recording is complete it:

1. Reassembles the audio.
2. Splits it into Segments of at most 60 s at silences and leaves silences longer than 2 s out of what the Engine hears, keeping an offset map so every time maps back to the original audio ([`Segmenter`](../Packages/WristKit/Sources/PipelineKit/Segmenter.swift)).
3. Adds context: the Wearer's Profile, Learned terms and Keywords, the calendar event the Recording overlapped, the Marks, and the recorded-at time and time zone.
4. Calls the Engine.
5. Validates the draft: drops Items whose Evidence cites unknown Segments, shortens wrist text, maps Evidence times back.
6. Resolves auto Mode, assigns a Series for recurring events, stores the Note, notifies the Watch.
7. Runs the Rules and delivers to each chosen Destination, recording the result per Destination.

With no Engine set up, a Recording waits as a queued Note. Without a network it stays queued and is retried on a backoff schedule and when the network returns; a Note that fails for good shows Retry.

### Engines and Destinations

The rest of the app talks to one `Engine` protocol and one `Destination` protocol. Adding a service is one adapter; capture, storage and Rules do not change ([ADR-0004](adr/0004-engines-and-destinations-are-seams.md)).

- The OpenAI Engine (today): `gpt-transcribe` for transcription and an OpenAI model for extraction, called from the iPhone with the Wearer's key. Model IDs and prices live only in [`ModelConfiguration`](../Packages/WristKit/Sources/EngineKit/ModelConfiguration.swift) ([research](research/openai-audio-models.md)).
- The Apple Engine (planned, [#21](https://github.com/canhta/WristNote/issues/21)): on-device SpeechTranscriber and Foundation Models with Private Cloud Compute ([research](research/apple-only-path.md)).
- Who said what comes from the words in the transcript, not from voice loudness ([ADR-0003](adr/0003-speaker-from-transcript-not-acoustics.md)).
- Destinations are Reminders, the share sheet and Shortcuts ([research](research/note-export.md)). The Watch is not a Destination; it is told about every Note directly.

### Storage

- Notes are SwiftData models kept CloudKit-compatible (no unique constraints, optional relationships with inverses). iCloud sync of Notes is switched on just before launch; audio never syncs ([ADR-0005](adr/0005-icloud-syncs-notes-not-audio-watch-via-iphone.md)).
- Notes, Chunks and audio use file protection `completeUntilFirstUserAuthentication` so a locked iPhone can still finish a Note ([ADR-0006](adr/0006-file-protection-until-first-unlock.md)).
- Rules and the Profile live in `UserDefaults` on the iPhone and do not sync.

## Eval

`Eval/` is a macOS command-line tool that runs an Engine over fixture Recordings and scores the Notes against gold Notes. Fixtures are split into a dev set for tuning prompts (`Eval/Fixtures/dev`) and a golden set of real recordings held out for decisions, which stays in the git-ignored `Eval/Fixtures/golden` and is never committed ([ADR-0008](adr/0008-eval-dev-set-and-golden-set.md)). Usage is in the [README](../README.md#tests-and-eval) and [AGENTS.md](../AGENTS.md#commands).

## Decision records

| ADR | Decision |
|---|---|
| [0001](adr/0001-no-backend-apple-ai-with-optional-byok.md) | No backend and no login; Apple Engine first, the Wearer's own OpenAI key otherwise |
| [0002](adr/0002-minimum-ios-watchos-27.md) | Minimum OS is iOS 27 and watchOS 27 |
| [0003](adr/0003-speaker-from-transcript-not-acoustics.md) | Who said what comes from the transcript, not loudness |
| [0004](adr/0004-engines-and-destinations-are-seams.md) | Engines and Destinations sit behind seams |
| [0005](adr/0005-icloud-syncs-notes-not-audio-watch-via-iphone.md) | iCloud syncs Notes, not audio; the Watch gets Notes from the iPhone |
| [0006](adr/0006-file-protection-until-first-unlock.md) | File protection until first unlock |
| [0007](adr/0007-open-chunk-is-pcm-until-it-closes.md) | The open Chunk is PCM until it closes |
| [0008](adr/0008-eval-dev-set-and-golden-set.md) | Eval has a dev set and a held-out golden set |

## Research

Each note under [docs/research/](research/) cites primary sources and marks what it could not confirm:

- [apple-only-path.md](research/apple-only-path.md): on-device transcription, Foundation Models, Private Cloud Compute
- [openai-audio-models.md](research/openai-audio-models.md): OpenAI transcription and extraction models
- [platform-and-legal.md](research/platform-and-legal.md): watchOS recording, on-device speech, recording consent
- [watchos-controls.md](research/watchos-controls.md): Controls, the complication and the Action button
- [note-export.md](research/note-export.md): Destinations
- [apple-hig.md](research/apple-hig.md): Human Interface Guidelines that apply
- [apple-design-language.md](research/apple-design-language.md): Apple's current design language and the SwiftUI APIs for it
- [backend-platform.md](research/backend-platform.md): the server options ADR-0001 set aside
- [competitors.md](research/competitors.md): other note takers
