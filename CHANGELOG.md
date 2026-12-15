# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- Record on the Watch from the app, a Control, the complication or the Action button ([#5](https://github.com/canhta/WristNote/issues/5), [#18](https://github.com/canhta/WristNote/issues/18)).
- Pause, resume, Undo, Marks and haptics while recording ([#12](https://github.com/canhta/WristNote/issues/12), [#19](https://github.com/canhta/WristNote/issues/19)).
- Chunks move to the iPhone while recording and leave the Watch only after receipt ([#6](https://github.com/canhta/WristNote/issues/6)).
- iPhone pipeline: Segments, silence removal, validation and storage ([#4](https://github.com/canhta/WristNote/issues/4), [#13](https://github.com/canhta/WristNote/issues/13)).
- OpenAI Engine with the Wearer's own key and background uploads ([#8](https://github.com/canhta/WristNote/issues/8), [#28](https://github.com/canhta/WristNote/issues/28)).
- Memo, meeting and lecture Notes with Evidence you can replay ([#10](https://github.com/canhta/WristNote/issues/10), [#14](https://github.com/canhta/WristNote/issues/14)).
- Flagged Marks and the meeting start sound ([#16](https://github.com/canhta/WristNote/issues/16), [#44](https://github.com/canhta/WristNote/issues/44)).
- Notes on the Watch, with Add to Reminders and delete ([#10](https://github.com/canhta/WristNote/issues/10), [#36](https://github.com/canhta/WristNote/issues/36)).
- Ask a Question about a Note from the Watch ([#22](https://github.com/canhta/WristNote/issues/22)).
- Reminders and share sheet Destinations ([#11](https://github.com/canhta/WristNote/issues/11)).
- Rules and Shortcuts actions ([#26](https://github.com/canhta/WristNote/issues/26), [#46](https://github.com/canhta/WristNote/issues/46)).
- Calendar context, Series, timeline, filters and search ([#15](https://github.com/canhta/WristNote/issues/15), [#17](https://github.com/canhta/WristNote/issues/17), [#40](https://github.com/canhta/WristNote/issues/40)).
- Profile vocabulary and Learned terms ([#23](https://github.com/canhta/WristNote/issues/23)).
- Audio retention, data disclosure and a monthly usage meter ([#24](https://github.com/canhta/WristNote/issues/24), [#41](https://github.com/canhta/WristNote/issues/41)).
- Offline queue and Retry ([#25](https://github.com/canhta/WristNote/issues/25), [#34](https://github.com/canhta/WristNote/issues/34)).
- Three-step onboarding ([#39](https://github.com/canhta/WristNote/issues/39)).
- Eval tool with dev and golden sets ([#8](https://github.com/canhta/WristNote/issues/8), [#37](https://github.com/canhta/WristNote/issues/37), [ADR-0008](docs/adr/0008-eval-dev-set-and-golden-set.md)).
- Release workflow: a `v*` tag uploads a build to TestFlight and publishes a GitHub Release ([#65](https://github.com/canhta/WristNote/issues/65), [ADR-0011](docs/adr/0011-release-signing-and-secrets.md)).
- CI on every push ([#2](https://github.com/canhta/WristNote/issues/2), [#29](https://github.com/canhta/WristNote/issues/29)).
- Vietnamese, complete, next to English: every screen on iPhone and Watch, Controls and the complication, Shortcuts actions, notifications, permission prompts, the OpenAI disclosure and the built-in Templates, from one String Catalog table per feature ([#51](https://github.com/canhta/WristNote/issues/51)).
- Apache-2.0 license and contributor docs.

### Fixed

- The open Chunk survives the app being killed ([#31](https://github.com/canhta/WristNote/issues/31)).
- A Chunk the iPhone failed to store stays on the Watch ([#30](https://github.com/canhta/WristNote/issues/30)).
- An interrupted, suspended Recording still gets its final Chunk ([#32](https://github.com/canhta/WristNote/issues/32)).
- Deleting a Note on the Watch reaches the iPhone ([#33](https://github.com/canhta/WristNote/issues/33)).
- Watch status updates no longer pile up out of range ([#35](https://github.com/canhta/WristNote/issues/35)).
- A Note's time is when recording started ([#38](https://github.com/canhta/WristNote/issues/38)).
- A failed microphone start leaves no empty Note ([#48](https://github.com/canhta/WristNote/issues/48)).
- A late OpenAI reply is reused instead of reprocessing ([#49](https://github.com/canhta/WristNote/issues/49)).

[Unreleased]: https://github.com/canhta/WristNote/commits/main
