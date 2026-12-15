# Contributing to WristNote

This file covers how to set up the project, the checks every change must pass, and the rules the codebase follows.

## Before you start

- For a bug, open an issue with the bug report form. Leave out Note content, transcripts, audio and API keys.
- For a feature or a larger change, open an issue or a [Discussion](https://github.com/canhta/WristNote/discussions) first, so we can agree on the shape before you write code. The product spec is [#1](https://github.com/canhta/WristNote/issues/1); a change that goes against it, or against an ADR, needs that conversation.
- For a security problem, do not open an issue. Follow [SECURITY.md](SECURITY.md).

## Setup

You need a Mac with Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```sh
git clone https://github.com/canhta/WristNote.git
cd WristNote
xcodegen generate        # run again after any change to project.yml or the targets
open WristNote.xcodeproj
```

The `.xcodeproj` is generated and never committed. Create the paired simulators once:

```sh
xcrun simctl pair \
  "$(xcrun simctl create 'WristNote Watch' com.apple.CoreSimulator.SimDeviceType.Apple-Watch-SE-3-44mm)" \
  "$(xcrun simctl create 'WristNote iPhone' com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)"
```

Live Eval runs and live Engine tests read an OpenAI key from `privates/.env` (`OPENAI_API_KEY=...`). That folder is gitignored. Never paste a key into code, a test, an issue or a log.

## Checks

Every change must pass these locally before it is pushed. CI runs the same steps on every push and on pull requests from forks.

```sh
swift test --package-path Packages/WristKit
swift build --package-path Eval
swift test --package-path Eval
swift format --in-place --recursive Apps Packages Eval
swift format lint --strict --recursive Apps Packages Eval   # must print nothing
xcodebuild -scheme WristNote -destination 'platform=iOS Simulator,name=WristNote iPhone' build
xcodebuild -scheme 'WristNote Watch App' -destination 'platform=watchOS Simulator,name=WristNote Watch' build
```

The simulator cannot run `transferFile`, `transferUserInfo`, wrist-down recording or Apple Intelligence reliably. If your change depends on one of them, say in the pull request what you tested on a device and what you could not test.

## How the code is written

[AGENTS.md](AGENTS.md) is the full guide. It is written for coding agents and applies to people as well. In short:

- Types, functions, tests and issues use the terms in [GLOSSARY.md](GLOSSARY.md): `Note`, not `Memo`; `Wearer`, not `User`; `Chunk` and `Segment`, not `Part`.
- Architecture decisions are recorded in [docs/adr/](docs/adr/). Read the relevant ADR before changing what it covers. To change a decision, write a new ADR and delete the old one in the same change.
- All logic lives in `Packages/WristKit`; the app targets only hold screens and wiring. A new Engine or Destination is a new adapter behind its protocol, and capture, storage and Rules do not change.
- Write the test first, at the seam: the iPhone pipeline, the Engine contract through Eval, or Watch capture with a scripted audio source. Fakes stand in for Engines, Destinations, audio sources and transports; internal types are not mocked. Tests check what can be observed: the stored Note, its status, what a Destination received. When a test fails, fix the code, not the test, unless the test itself is wrong.
- Strict concurrency stays on. No `@unchecked Sendable`, no `nonisolated(unsafe)`, no force unwraps or `try!` in production code.
- A Chunk is deleted on the Watch only after the iPhone confirms it has it. If you are unsure, keep the audio.
- Logs carry IDs, durations and usage only. No transcript, audio or Note content goes into a log.
- Prompts are tuned on the `dev` fixtures only. The `golden` set is held out for decisions between Engines, models or prompt versions and never enters this repository; do not open it, and do not change a prompt because of a golden result ([ADR-0008](docs/adr/0008-eval-dev-set-and-golden-set.md)).

### One version of everything

WristNote has not shipped and has no users, so there is no old data to stay compatible with. Each behaviour has exactly one implementation:

- When a design changes, replace the old code and delete it in the same change.
- When you change a type or a function signature, update every caller in the same change.
- No compatibility shims, deprecated paths, `V2` or `Legacy` types, or feature flags that keep an old behaviour alive.
- Data on simulators and test devices can be reset; we do not write migrations for it.

The one future exception is the production CloudKit schema after the App Store launch ([ADR-0005](docs/adr/0005-icloud-syncs-notes-not-audio-watch-via-iphone.md)).

## Proposing a change

External contributors:

1. Fork the repository and create a branch.
2. Keep the pull request to one issue. Put unrelated fixes in their own pull request or issue.
3. Run the checks above.
4. Open a pull request and fill in the template: what changed, which issue it closes, and how you verified it.

The maintainer works differently: tickets are pushed straight to `main` after the same checks pass, and CI on `main` must stay green. That is why you will see few merged pull requests in the history.

### Commit messages

- The subject says what the change does, in one line: `Count Question answers in the usage meter (#41)`. An area prefix is fine when it helps: `Eval: score Item kind and owner`.
- Reference the issue. The commit that finishes an issue says `Closes #N`.
- Use the body, if needed, to say why. The diff already shows what.

## License

By contributing, you agree that your contributions are licensed under the [Apache License 2.0](LICENSE), as stated in section 5 of the license.
