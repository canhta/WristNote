# Changelog

All notable changes to WristNote are recorded here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

v1 is built against the spec in [#1](https://github.com/canhta/WristNote/issues/1) and has not been released. The project's marketing version is 0.1.0.

### Added

- Recording on the Watch in memo, meeting, lecture or auto Mode, from the app, a Control, the complication or the Action button. Pause, resume, a 3-second Undo after Stop, Marks, and haptics for each state ([#5](https://github.com/canhta/WristNote/issues/5), [#12](https://github.com/canhta/WristNote/issues/12), [#18](https://github.com/canhta/WristNote/issues/18), [#19](https://github.com/canhta/WristNote/issues/19)).
- Chunks move from the Watch to the iPhone during the Recording and are deleted on the Watch only after the iPhone acknowledges them ([#6](https://github.com/canhta/WristNote/issues/6)).
- The iPhone pipeline: reassembly, Segments with long silences removed and an offset map, the Engine call, validation and storage ([#4](https://github.com/canhta/WristNote/issues/4), [#13](https://github.com/canhta/WristNote/issues/13)).
- The OpenAI Engine with the Wearer's own key, using `gpt-transcribe`, with uploads that continue in the background ([#8](https://github.com/canhta/WristNote/issues/8), [#28](https://github.com/canhta/WristNote/issues/28)).
- Memo, meeting and lecture Notes with Commitments, Asks, Follow-ups, decisions and key points, each with Evidence you can replay ([#10](https://github.com/canhta/WristNote/issues/10), [#14](https://github.com/canhta/WristNote/issues/14)).
- Flagged Marks in the Note, and an audible start sound in meeting Mode recorded in the Note ([#16](https://github.com/canhta/WristNote/issues/16), [#44](https://github.com/canhta/WristNote/issues/44)).
- Notes on the Watch: a notification, pages per kind of Item, recent Notes on the home screen, Add to Reminders with its result, and delete ([#10](https://github.com/canhta/WristNote/issues/10), [#36](https://github.com/canhta/WristNote/issues/36)).
- Asking a Question about a Note by dictation on the Watch, answered with Evidence ([#22](https://github.com/canhta/WristNote/issues/22)).
- Reminders and share sheet Destinations ([#11](https://github.com/canhta/WristNote/issues/11)).
- Rules, and the Shortcuts actions `Get Latest Note` and `Get Notes in Series` ([#26](https://github.com/canhta/WristNote/issues/26), [#46](https://github.com/canhta/WristNote/issues/46)).
- Calendar context and automatic Series; a day-by-day timeline, Mode filters, transcript search and the next calendar event on the iPhone ([#15](https://github.com/canhta/WristNote/issues/15), [#17](https://github.com/canhta/WristNote/issues/17), [#40](https://github.com/canhta/WristNote/issues/40)).
- Profile, vocabulary and Learned terms from corrected transcripts ([#23](https://github.com/canhta/WristNote/issues/23)).
- Audio retention settings, the disclosure before data leaves the device, and a monthly usage meter for the Wearer's key that counts Questions too ([#24](https://github.com/canhta/WristNote/issues/24), [#41](https://github.com/canhta/WristNote/issues/41)).
- An offline queue, automatic retry when the network returns, and Retry for failed Notes ([#25](https://github.com/canhta/WristNote/issues/25), [#34](https://github.com/canhta/WristNote/issues/34)).
- Three-step onboarding, including Calendar ([#39](https://github.com/canhta/WristNote/issues/39)).
- The Eval tool, with Item kind and owner scoring, repeat runs, a dev set for tuning and a held-out golden set for decisions, kept outside the public repository, and `eval draft-gold` for drafting gold Notes ([#8](https://github.com/canhta/WristNote/issues/8), [#37](https://github.com/canhta/WristNote/issues/37), [ADR-0008](docs/adr/0008-eval-dev-set-and-golden-set.md)).
- CI on every push: the WristKit and Eval test suites, the format lint and both app builds ([#2](https://github.com/canhta/WristNote/issues/2), [#29](https://github.com/canhta/WristNote/issues/29)).
- Apache-2.0 license, contributor docs, issue forms and a security policy.

### Fixed

- The Watch no longer loses the open Chunk (up to 30 s) when the app is killed mid-Recording ([#31](https://github.com/canhta/WristNote/issues/31)).
- A Chunk the iPhone fails to store is no longer deleted on the Watch ([#30](https://github.com/canhta/WristNote/issues/30)).
- A Recording whose Watch app is suspended during an interruption still gets its final Chunk ([#32](https://github.com/canhta/WristNote/issues/32)).
- Deleting a Note on the Watch reaches the iPhone and is not undone by a late Chunk ([#33](https://github.com/canhta/WristNote/issues/33)).
- Watch status updates no longer pile up while the iPhone is out of range ([#35](https://github.com/canhta/WristNote/issues/35)).
- A Note's time is when the Recording started, not when its Chunks arrived ([#38](https://github.com/canhta/WristNote/issues/38)).
- A Recording whose microphone fails to start no longer comes back as an empty partial Note ([#48](https://github.com/canhta/WristNote/issues/48)).
- An OpenAI reply that lands after the iPhone app was quit is used instead of reprocessing the Note ([#49](https://github.com/canhta/WristNote/issues/49)).

[Unreleased]: https://github.com/canhta/WristNote/commits/main
