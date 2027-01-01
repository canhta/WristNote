# Architecture

The Watch records. The iPhone turns the Recording into a Note and sends it back. There is no server. Terms are defined in [GLOSSARY.md](../GLOSSARY.md).

```mermaid
sequenceDiagram
  participant W as Watch
  participant P as iPhone
  participant E as Engine
  participant D as Destinations
  W->>P: Chunk every 30 s (transferFile)
  P-->>W: receipt, then the Watch deletes the Chunk
  P->>P: reassemble, split into Segments
  P->>E: audio and context
  E-->>P: draft Note
  P->>P: validate, store
  P-->>W: Note (transferUserInfo and a notification)
  P->>D: Reminders, webhook, share, Shortcuts, by Rule
```

## Code

The app targets in `Apps/` hold screens and wiring. All logic is in the Swift package `Packages/WristKit`, one module per seam.

`NoteKit` has the domain types: Note, Recording, Item, Series, Rule, Template, Profile. It depends on nothing.

`CaptureKit` records on the Watch in 30 s Chunks. The open Chunk is written as PCM, so a killed app loses nothing ([ADR-0007](adr/0007-open-chunk-is-pcm-until-it-closes.md)). On the iPhone it also hands a copy of the audio to a `LiveTranscriber`, for the words on screen ([ADR-0015](adr/0015-the-live-transcript-is-read-along-and-never-kept.md)).

`TransferKit` moves Chunks to the iPhone and messages back. A Chunk is deleted on the Watch only after the iPhone acknowledges it.

`EngineKit` has the `Engine` protocol and its two adapters, the Apple Engine and the OpenAI Engine; transcription and writing each run on either. Model IDs and prices live only in `ModelConfiguration`.

`DestinationKit` has the `Destination` protocol, Reminders, the webhook, share text and Shortcuts. A to-do reaches a Destination once ([ADR-0013](adr/0013-to-dos-are-items-the-wearer-ticks-and-sends-once.md)).

`PipelineKit` is the iPhone pipeline. It reassembles audio, finds who speaks when, cuts long silences, calls the Engine, checks the draft, stores the Note, tells the Watch and runs the Rules.

`SpeakerKit` tells the voices in a Recording apart, on the iPhone, behind PipelineKit's `SpeakerFinder` ([ADR-0014](adr/0014-voices-are-told-apart-on-the-iphone.md)).

`DesignKit` holds the design tokens and the views both apps share ([DESIGN.md](../DESIGN.md)).

A new Engine or Destination is one adapter behind its protocol ([ADR-0004](adr/0004-engines-and-destinations-are-seams.md)). `Eval/` is a command-line tool that scores Engines against fixtures ([ADR-0008](adr/0008-eval-dev-set-and-golden-set.md)).

## Decisions

- [0001](adr/0001-no-backend-apple-ai-with-optional-byok.md): no backend; Apple Engine first, the Wearer's own OpenAI key otherwise
- [0002](adr/0002-minimum-ios-watchos-27.md): iOS 27 and watchOS 27 minimum
- [0004](adr/0004-engines-and-destinations-are-seams.md): Engines and Destinations are seams
- [0005](adr/0005-icloud-syncs-notes-not-audio-watch-via-iphone.md): iCloud syncs Notes, not audio; the Watch gets Notes from the iPhone
- [0006](adr/0006-file-protection-until-first-unlock.md): files are protected until first unlock
- [0007](adr/0007-open-chunk-is-pcm-until-it-closes.md): the open Chunk is PCM
- [0008](adr/0008-eval-dev-set-and-golden-set.md): Eval dev and golden sets
- [0009](adr/0009-eval-methodology.md): Eval scores each stage with a calibrated judge and paired statistics
- [0010](adr/0010-note-language-follows-the-speech.md): a Note is written in the language the Wearer mostly spoke
- [0011](adr/0011-release-signing-and-secrets.md): release signing and secrets
- [0012](adr/0012-templates-shape-the-summary-never-the-items.md): Templates shape the summary, never the Items
- [0013](adr/0013-to-dos-are-items-the-wearer-ticks-and-sends-once.md): to-dos are ticked off, and sent to Reminders once
- [0014](adr/0014-voices-are-told-apart-on-the-iphone.md): voices are told apart on the iPhone

Cited research is in [docs/research/](research/).
