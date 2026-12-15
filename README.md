# WristNote

Tap your Apple Watch to record. Your iPhone writes a Note of what you promised, what you were asked and what you are waiting on.

[![CI](https://github.com/canhta/WristNote/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/canhta/WristNote/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![iOS 27 | watchOS 27](https://img.shields.io/badge/platforms-iOS%2027%20%7C%20watchOS%2027-lightgrey.svg)

![WristNote on the Watch and the iPhone: recording, the Notes list, a Note, and an answer on the wrist](docs/images/hero.png)

- Start and stop a memo, meeting or lecture with one tap on the Watch, a Control or the Action button.
- Each Note lists your Commitments, the Asks made of you and your Follow-ups, and every line plays back the audio it came from.
- The Note arrives on your wrist. Ask it a question by voice and get a short answer.
- Commitments go to Reminders. Share Notes, or route them with Rules and Shortcuts.
- No account and no WristNote server. Today it uses your own OpenAI key, stored in the iPhone Keychain; a free Apple Intelligence option is planned ([#21](https://github.com/canhta/WristNote/issues/21)).

Not on the App Store yet. It will ship as "WristNote: AI Note Taker".

## Run it

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/canhta/WristNote.git && cd WristNote
xcodegen generate
swift test --package-path Packages/WristKit
open WristNote.xcodeproj
```

Run the `WristNote` scheme on an iPhone paired with a Watch, then add your OpenAI key in the app. Watch-to-iPhone transfer does not work reliably in the simulator.

[Architecture](docs/ARCHITECTURE.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Tiếng Việt](README.vi.md) · [License](LICENSE) · [For AI agents](AGENTS.md)
