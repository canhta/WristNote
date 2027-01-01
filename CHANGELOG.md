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
- Templates: built-in and your own, chosen per Note, Series, Rule or Mode, with a preview and re-writing a Note; the Watch shows the Template's name while recording. OpenAI writes a Template's sections; its to-dos never change with it ([#102](https://github.com/canhta/WristNote/issues/102), [#75](https://github.com/canhta/WristNote/issues/75), [#76](https://github.com/canhta/WristNote/issues/76), [ADR-0012](docs/adr/0012-templates-shape-the-summary-never-the-items.md)).
- A new look on both devices: the lime accent, the voice ring, Liquid Glass controls, motion and the app icon ([#52](https://github.com/canhta/WristNote/issues/52), [#69](https://github.com/canhta/WristNote/issues/69), [DESIGN.md](DESIGN.md)).
- Eval scores each stage with a calibrated judge, confidence intervals and paired comparisons, on synthetic and real-speech fixtures, with recorded cassettes checked offline in CI ([#55](https://github.com/canhta/WristNote/issues/55), [#56](https://github.com/canhta/WristNote/issues/56), [#57](https://github.com/canhta/WristNote/issues/57), [#58](https://github.com/canhta/WristNote/issues/58), [#59](https://github.com/canhta/WristNote/issues/59), [#60](https://github.com/canhta/WristNote/issues/60), [#61](https://github.com/canhta/WristNote/issues/61), [#67](https://github.com/canhta/WristNote/issues/67), [#68](https://github.com/canhta/WristNote/issues/68), [ADR-0009](docs/adr/0009-eval-methodology.md)).
- Record on the iPhone, with a Live Activity, and import audio files or share them from Voice Memos and Files ([#109](https://github.com/canhta/WristNote/issues/109)).
- A live transcript while the iPhone records, made on the device; and the record screen swipes down to a bar, so the rest of the app is usable meanwhile ([#125](https://github.com/canhta/WristNote/issues/125), [ADR-0015](docs/adr/0015-the-live-transcript-is-read-along-and-never-kept.md)).
- Share or copy the transcript, and a Transcript Only setting for Writing ([#126](https://github.com/canhta/WristNote/issues/126)).
- Send Notes Automatically: one page for where Notes go by themselves, and a Webhook that posts each ready Note to your own address ([#128](https://github.com/canhta/WristNote/issues/128)).
- To-dos with a title, details, date, time and urgency: Up Next on the iPhone, tick off, edit, delete with Undo, and choose which go to Reminders ([#112](https://github.com/canhta/WristNote/issues/112), [#120](https://github.com/canhta/WristNote/issues/120)).
- Recording styles for the Watch, chosen in Settings.
- Release workflow: a `v*` tag uploads a build to TestFlight and publishes a GitHub Release ([#65](https://github.com/canhta/WristNote/issues/65), [ADR-0011](docs/adr/0011-release-signing-and-secrets.md)).
- CI on every push, a docs check (links, spelling, workflows) and CodeQL for the workflows ([#2](https://github.com/canhta/WristNote/issues/2), [#29](https://github.com/canhta/WristNote/issues/29), [#62](https://github.com/canhta/WristNote/issues/62), [#63](https://github.com/canhta/WristNote/issues/63), [#64](https://github.com/canhta/WristNote/issues/64)).
- TestFlight builds declare export compliance, so they skip the encryption question ([#66](https://github.com/canhta/WristNote/issues/66)).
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
- An OpenAI account with no credit is reported as out of credit, not as rate limited ([#71](https://github.com/canhta/WristNote/issues/71)).
- Recent Notes on the Watch are hidden while a Recording is open ([#87](https://github.com/canhta/WristNote/issues/87)).
- With storage full, a Recording says it isn't saving, and what it holds is saved once there is room.
- A Recording with no speech is listed as "No Speech Heard" and never gets invented to-dos.
- Apple Intelligence no longer writes to-dos nobody said, gives them the day that was said, and replay starts where an Item was said ([#123](https://github.com/canhta/WristNote/issues/123)).
- A flagged Mark is about the words said at it, not the whole stretch around it ([#82](https://github.com/canhta/WristNote/issues/82)).
- In a meeting, what others promise is no longer listed as yours as often: the iPhone tells the voices apart before the Note is written ([#92](https://github.com/canhta/WristNote/issues/92), [ADR-0014](docs/adr/0014-voices-are-told-apart-on-the-iphone.md)).
- To-dos already done are not sent to Reminders automatically ([#122](https://github.com/canhta/WristNote/issues/122)).

[Unreleased]: https://github.com/canhta/WristNote/commits/main
