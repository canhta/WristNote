# WristNote

Tap your Apple Watch to record. Your iPhone writes a Note of what you promised, what you were asked and what you are waiting on.

[![CI](https://github.com/canhta/WristNote/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/canhta/WristNote/actions/workflows/ci.yml)
[![License: Apache-2.0](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE)
![iOS 27 | watchOS 27](https://img.shields.io/badge/platforms-iOS%2027%20%7C%20watchOS%2027-lightgrey.svg)

![WristNote on the Watch and the iPhone: recording, Up Next with the Notes, a Note, and its to-dos on the wrist](docs/images/hero.png)

- Record a memo, meeting or lecture with one tap on the Watch, a Control or the Action button, or on the iPhone. Import audio files, or share them from Voice Memos.
- Each Note lists your Commitments, the Asks made of you and your Follow-ups. Play back the moment each came from.
- To-dos gather in Up Next: tick them off, or send them to Reminders. Rules and Shortcuts take Notes further.
- The Note comes back to your wrist. Ask it a question by voice and get a short answer.
- Templates shape the summary, for a 1:1, a brainstorm or your own format.
- English and Vietnamese, in the app and in your Notes.
- No account and no WristNote server. Notes are written with your own OpenAI key, kept in the iPhone Keychain, or without one by Apple Intelligence on iPhones that have it. Templates need OpenAI.

Not on the App Store yet. It will ship as "WristNote: AI Note Taker".

## Run it

Build: see [Commands](AGENTS.md#commands). Run the `WristNote` scheme on an iPhone paired with a Watch, then add your OpenAI key in the app, or use Apple Intelligence. Watch-to-iPhone transfer does not work reliably in the simulator.

[Architecture](docs/ARCHITECTURE.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [License](LICENSE) · [For AI agents](AGENTS.md)
