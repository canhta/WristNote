# WristNote

Tap your Apple Watch to record a memo, a meeting or a lecture. Your iPhone turns the Recording into a Note written for you: what you promised, what people asked of you, what you are waiting on, with the audio behind each line.

[![CI](https://github.com/canhta/WristNote/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/canhta/WristNote/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![Platforms: iOS 27, watchOS 27](https://img.shields.io/badge/platforms-iOS%2027%20%7C%20watchOS%2027-lightgrey.svg)
![Swift 6](https://img.shields.io/badge/Swift-6-orange.svg)

[Tiếng Việt](README.vi.md)

<p>
  <img src="docs/images/watch-recording.png" alt="Watch recording a memo: timer at 0:14, Mark and Pause buttons, Stop" height="260">
  <img src="docs/images/iphone-notes-light.png" alt="iPhone Notes list with the next calendar event and a Record on Watch button" height="260">
  <img src="docs/images/iphone-note-dark.png" alt="A Note in dark mode: a flagged moment, Commitments and Asks, each with a play button for its Evidence" height="260">
  <img src="docs/images/watch-ask-answer.png" alt="Watch answering the question 'What did Minh want by Thursday?' with Evidence to play" height="260">
</p>

WristNote is not on the App Store yet. It will ship under the name "WristNote: AI Note Taker".

## What it does

You start a Recording from the Watch app, a watch-face complication, a Control or the Action button, and stop it with one tap. Audio moves to the iPhone in 30-second Chunks while you are still recording. When you stop, the iPhone writes the Note and sends it back to your wrist with a notification.

A Recording has a Mode:

- Memo: a short thought becomes a title, a one-line summary and tasks.
- Meeting: your Commitments, the Asks made of you, your Follow-ups, decisions and key points. Each Item shows its owner and a due date when one was said ("by Friday" becomes a date).
- Lecture: key points, terms and review questions.
- Auto: the Mode is chosen after the Recording (memo if it is two minutes or shorter).

While recording you can place a Mark on a moment that matters. The Note then summarises what was said around it. Every Item cites its Evidence, the Segments of audio it came from, and you can play that audio on the iPhone or the Watch.

On the Watch you can read a Note as pages, add its Items to Reminders, delete it, or dictate a Question about it ("what did Minh want by Thursday?") and get a short Answer with the audio it came from.

On the iPhone, Notes are listed by day, can be filtered by Mode and searched by transcript. A Recording made during a calendar event takes the event's title and attendees, and Notes from the same recurring event are grouped into a Series.

Notes go out to Destinations:

- Reminders: your Commitments, with due dates and a link back to the Note, in the list you choose.
- The share sheet, for Notes, Mail or any other app.
- Shortcuts: `Get Latest Note` and `Get Notes in Series`, plus `Start Recording` and `Toggle Recording`.

A Rule sends matching Notes to a Destination without you doing anything: "when a Note is in Series X, has Mode Y or contains word Z".

English, Vietnamese-accented English and mixed Vietnamese and English speech are the target. Vietnamese across the whole UI is in progress ([#51](https://github.com/canhta/WristNote/issues/51)).

The words above (Wearer, Recording, Chunk, Segment, Note, Item, Mark, Series, Rule, Destination, Engine) have exact meanings, listed in [GLOSSARY.md](GLOSSARY.md).

## Privacy

- There is no WristNote server and no account. The app talks only to Apple's services and, if you add a key, to OpenAI.
- Today the Engine that turns audio into a Note is OpenAI, called from the iPhone with your own API key (`gpt-transcribe` for transcription). The key is stored in the iPhone Keychain with `AfterFirstUnlockThisDeviceOnly`: it never syncs and is never shown again. The app tells you which service will process your audio before anything leaves the device.
- An Apple Engine is planned: on-device transcription and Apple's Foundation Models with Private Cloud Compute, no key and no cost on iPhones that support Apple Intelligence ([#21](https://github.com/canhta/WristNote/issues/21), [ADR-0001](docs/adr/0001-no-backend-apple-ai-with-optional-byok.md)).
- Audio is deleted on the Watch only after the iPhone confirms it has it. On the iPhone you choose how long audio is kept: delete after processing, 7 days, or keep.
- Notes and audio are stored with file protection `completeUntilFirstUserAuthentication` so the iPhone can finish a Note while locked in your pocket ([ADR-0006](docs/adr/0006-file-protection-until-first-unlock.md)).
- Logs carry IDs, durations and usage. Transcripts, audio and Note content never go into logs.
- A usage screen shows what your key has spent per month in audio minutes and tokens.

## Architecture

Two thin app targets (iPhone, Watch) and a widgets target sit on one Swift package, `Packages/WristKit`, with one module per seam:

| Module | Runs on | What it holds |
|---|---|---|
| NoteKit | both | The domain: Note, Recording, Item, Series, Rule, Profile |
| CaptureKit | Watch | Recording from the microphone, 30 s Chunk rotation, crash-safe open Chunk |
| TransferKit | both | Chunk transfer Watch → iPhone, receipts, reassembly, messages back to the Watch |
| EngineKit | iPhone | The `Engine` protocol and the OpenAI Engine, prompts, model configuration |
| DestinationKit | iPhone | The `Destination` protocol, Reminders, share text, Shortcuts |
| PipelineKit | iPhone | Chunks → Segments → Engine → validated, stored Note → Watch and Destinations |

```mermaid
flowchart LR
  subgraph Watch
    R[Recorder<br/>CaptureKit] --> C[(Chunks on disk)]
  end
  subgraph iPhone
    I[Chunk inbox<br/>TransferKit] --> P[Pipeline<br/>PipelineKit]
    P --> E[Engine<br/>EngineKit]
    E --> P
    P --> S[(Stored Note<br/>SwiftData)]
    P --> D[Destinations<br/>Reminders, share, Shortcuts]
  end
  C -- transferFile --> I
  I -- receipt --> C
  P -- transferUserInfo + notification --> W[Note on the Watch]
```

A Chunk leaves the Watch disk only after its receipt arrives. Engines and Destinations are adapters behind protocols, so capture, storage and Rules do not know which one is running ([ADR-0004](docs/adr/0004-engines-and-destinations-are-seams.md)).

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) walks through the flow in more detail and links every ADR and research note.

## Getting started

You need:

- A Mac with Xcode 27 (iOS 27 and watchOS 27 SDKs)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The `.xcodeproj` is generated from `project.yml` and is not committed.
- For running on hardware: an iPhone on iOS 27 paired with an Apple Watch on watchOS 27, and an OpenAI API key.

```sh
git clone https://github.com/canhta/WristNote.git
cd WristNote
xcodegen generate
open WristNote.xcodeproj
```

The simulators are a pair. Create them once:

```sh
xcrun simctl pair \
  "$(xcrun simctl create 'WristNote Watch' com.apple.CoreSimulator.SimDeviceType.Apple-Watch-SE-3-44mm)" \
  "$(xcrun simctl create 'WristNote iPhone' com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)"
```

Build both apps from the command line:

```sh
xcodebuild -scheme WristNote -destination 'platform=iOS Simulator,name=WristNote iPhone' build
xcodebuild -scheme 'WristNote Watch App' -destination 'platform=watchOS Simulator,name=WristNote Watch' build
```

The simulator cannot run `transferFile`, `transferUserInfo`, wrist-down recording or Apple Intelligence reliably. Anything that depends on them has to be checked on a device.

## Tests and Eval

```sh
swift test --package-path Packages/WristKit       # the fast suite
swift build --package-path Eval && swift test --package-path Eval
swift format lint --strict --recursive Apps Packages Eval   # must print nothing
```

CI runs all of these and both app builds on every push and on pull requests from forks.

`Eval/` is a macOS command-line tool that scores an Engine against fixture Recordings with gold Notes: Commitment recall, hallucinated Items, Item kind and owner, and cost. It has two sets ([ADR-0008](docs/adr/0008-eval-dev-set-and-golden-set.md)):

- dev: synthetic fixtures. Prompts are tuned here, and every transcript and Item is visible.
- golden: real recordings with human-reviewed gold Notes, held out for decisions between Engines, models and prompt versions. They contain other people's voices, so they stay in the git-ignored `Eval/Fixtures/golden` on the maintainer's machine and are never committed. A golden run prints totals only and writes a record to `Eval/Results/`.

A live run calls OpenAI and needs a key in `privates/.env` (gitignored):

```sh
swift run --package-path Eval eval --env privates/.env              # dev set
swift run --package-path Eval eval --env privates/.env --show-items # with transcripts and Items
```

## Status and roadmap

v1 is built against the spec in [#1](https://github.com/canhta/WristNote/issues/1) and runs end to end with the OpenAI Engine. What is left before release is tracked as [open issues](https://github.com/canhta/WristNote/issues), mainly:

- The Apple Engine and automatic Engine choice ([#21](https://github.com/canhta/WristNote/issues/21)), and Ask on it ([#43](https://github.com/canhta/WristNote/issues/43))
- Real fixture recordings and the Eval report that picks models ([#9](https://github.com/canhta/WristNote/issues/9), [#20](https://github.com/canhta/WristNote/issues/20))
- Device spikes on an Apple Watch SE 3: wrist-down recording and Chunk transfer ([#7](https://github.com/canhta/WristNote/issues/7))
- Vietnamese UI ([#51](https://github.com/canhta/WristNote/issues/51))

[CHANGELOG.md](CHANGELOG.md) lists what is in v1 so far.

## Contributing

Bug reports, questions and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first; it covers setup, the checks a change must pass and the rules the codebase follows. Report security problems privately as described in [SECURITY.md](SECURITY.md). Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md).

## For AI agents

[AGENTS.md](AGENTS.md) (also loaded as [CLAUDE.md](CLAUDE.md)) is the working guide for coding agents: layout, commands, hard rules and how a ticket is worked. Agents should read it, [GLOSSARY.md](GLOSSARY.md) and [docs/adr/](docs/adr/) before changing code.

## License

Apache License 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
