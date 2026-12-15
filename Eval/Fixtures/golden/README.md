# Golden set

Held out. Used only to compare Engines, models or prompt versions for a decision (ADR-0008), never while tuning a prompt. Tune on `../dev` instead.

## What goes in

Real recordings from #9 (10+ memos, 10+ meetings; English, Vietnamese-accented English and mixed Vietnamese-English), each with a gold Note the human has reviewed. One folder per fixture, named as in "Naming" below, holding:

- `gold.json`: the gold Note, in the format of the dev fixtures, with `"reviewed": true` once the human has checked it. A golden run refuses the whole set while any gold Note says `"reviewed": false`.
- `transcript.txt`: the `gpt-transcribe` transcript `eval draft-gold` wrote, kept for reviewing the gold Note.
- `audio.m4a`: the Recording (AAC, mono, 16 kHz, as the iPhone reassembles it). Git ignores it (`.gitignore` here). See "Audio storage".

## Rules

- No prompt, schema or Engine edit is made by reading a golden result. A golden run prints scores per kind and in total only; `--show-items` is refused.
- Nobody runs golden to iterate. A run is made to decide, by someone the ADR names, and its record is committed under `Eval/Results`.
- Agents never open anything in this folder except this README. Nothing in `Sources`, `Tests` or the apps names a golden fixture or reads its `gold.json`. A test guards this.
- A fixture is added once, with its gold Note final. Changing a gold Note after a decision run needs a new decision run.
- A real recording never moves to `dev`. A new synthetic fixture goes to `dev`.

## Audio storage

Other people's voices stay out of git unless they agreed (ADR-0008). Proposed on #9:

- **In git:** `gold.json` and `transcript.txt` for every fixture.
- **Outside git:** every `audio.m4a`. The master copy lives in a folder outside the repository that you back up (for example an encrypted disk or a private cloud folder), named like the fixture: `<that folder>/<fixture>/audio.m4a`. To run golden, copy it into `Eval/Fixtures/golden/<fixture>/audio.m4a`, where `.gitignore` keeps it out of commits.
- **Exception:** a fixture where every voice is yours, or where every participant also agreed to the optional "keep the audio in the project repository" line of the consent script, may commit its audio. Add `!<fixture>/audio.m4a` to `.gitignore` in the same commit.

The full reasoning is on #9.

## Recording guide

### What to record

At least **10 memos and 10 meetings**. Mix the languages across both kinds, with at least 3 of each of these per kind:

- `en`: English.
- `accent`: English with a Vietnamese accent.
- `mixed`: Vietnamese and English mixed in the same Recording, as people really talk ("Mai em gửi cái deck cho anh Lan nhé").

**Memos** (20 s to 2 min, your voice only, Watch on your wrist):

- 1 to 5 things you will do, with real deadlines said in different ways: "tomorrow", "Friday", "next week", "by the 31st", "end of the month".
- Names of people and places, and at least one product or work term.
- Something that is not a to-do (a fact or an idea), and in a few memos a correction ("Thursday, no, Friday").
- Record in different places: a quiet room, walking outside, in a car or café.

**Meetings** (5 to 60 min, 2 to 6 people, Watch on your wrist on the table or in your lap, as you would really use it):

- Real meetings, not acted ones: one-to-ones, team syncs, calls on speaker, a vendor or client conversation.
- They should contain things **you** agree to do, things others ask of you that you do not take on, things others promise you, decisions, and key facts.
- At least 3 meetings of 30 minutes or more, so long Recordings with many Segments are covered.
- When the meeting is in your calendar, note the event title. It goes in `eventTitle`.
- Use the Mode you mean (Memo or Meeting) on the Watch rather than Auto, so the kind is unambiguous.

Lectures are optional. Name them `lecture-...` if you record some.

### Consent

Get consent from **every** participant other than you before you start recording. Vietnam's Personal Data Protection Law requires consent that is voluntary, informed (what data, why, who holds it, their rights) and recordable, and it counts voice as biometric data (`docs/research/platform-and-legal.md`, Part 3). The simplest recordable form is to read the script below at the start of the Recording and let each person answer out loud. If anyone declines or hesitates, do not record the meeting. Keep your own private list of who agreed to what and when, outside the repository.

> **English:** "Before we start: I'd like to record this meeting on my watch to test a note-taking app I'm building. The recording is transcribed by OpenAI and used only to check how well the app picks out action items. The transcript and the notes are kept in a private project repository, and the audio stays on my own storage, not shared with anyone else. You can ask me to delete it at any time. Is it OK with everyone if I record? *[each person answers]* And, optional: is it OK if the audio itself is also kept in the private project repository? *[each person answers]*"

> **Tiếng Việt:** "Trước khi bắt đầu: mình muốn ghi âm buổi họp này bằng đồng hồ để thử một ứng dụng ghi chú mình đang làm. Bản ghi được OpenAI chuyển thành văn bản và chỉ dùng để kiểm tra ứng dụng nhận ra các việc cần làm tốt đến đâu. Văn bản và ghi chú được lưu trong kho dự án riêng tư; file âm thanh chỉ nằm trong bộ nhớ của mình, không chia sẻ cho ai khác. Bạn có thể yêu cầu mình xoá bất cứ lúc nào. Mọi người có đồng ý cho mình ghi âm không? *[từng người trả lời]* Thêm một câu không bắt buộc: mọi người có đồng ý để chính file âm thanh cũng được lưu trong kho dự án riêng tư không? *[từng người trả lời]*"

If someone later asks for deletion, delete their fixture's audio master copy and its folder here, and say so on #9. Transcripts in git history need a history rewrite to remove, which is why audio, the most sensitive part, never goes there without consent.

### Naming

`<kind>-<nn>-<language>`: kind `memo`, `meeting` or `lecture` (scores group by it), a two-digit number counting per kind, and the language tag from above. For example `memo-03-mixed` or `meeting-07-accent`. No people's names, company names or topics in folder names, because they are visible in git.

### Get the audio off the iPhone

The app keeps each Recording's reassembled audio on the iPhone. Before recording:

1. iPhone: WristNote → Privacy → Audio → **Keep Audio: Keep**, so audio is not deleted after 7 days (the default). The labels may have moved if the screen has changed since this was written.
2. Make sure the Note shows up on the iPhone. Its audio is now `Library/Application Support/Audio/<note ID>.m4a` in the app's container.

To export, with the iPhone connected to the Mac and a build of WristNote installed from Xcode:

1. Xcode → Window → Devices and Simulators → your iPhone → Installed Apps → WristNote → the "…" (gear) button → **Download Container**.
2. In Finder, right-click the `.xcappdata` → Show Package Contents → `AppData/Library/Application Support/Audio/`.
3. Each file is one Note, named by its ID. Match it to the Recording by time and length (Quick Look plays it). Copy it to `<your audio folder>/<fixture>/audio.m4a`.

### Draft and review the gold Note

1. Draft (costs a few cents per memo, more for long meetings):

   ```sh
   swift run --package-path Eval eval draft-gold "<your audio folder>/<fixture>/audio.m4a" --kind meeting --env privates/.env
   ```

   This transcribes with `gpt-transcribe` and drafts the Items with `ModelConfiguration.goldDrafting` (`gpt-6.3-astra`), which is deliberately none of the extraction models being compared. It writes `gold.json` (`"reviewed": false`) and `transcript.txt` next to the audio, and never overwrites an existing `gold.json`.
2. Review `gold.json` while listening to the audio:
   - **Items**: every commitment, ask, follow-up, decision and key point a careful note-taker would want, and nothing that was not said. Fix kinds: a commitment is yours, a follow-up is someone else's promise to you, an ask is a request of you that you did not take on.
   - **mustMention**: 1 to 3 distinctive terms per Item that any correct version must contain. Use `a|b` for spellings and translations (`"ngân sách|budget"`). Too many terms make correct predictions fail; generic words make wrong ones pass.
   - **recordedAt** (ISO 8601, UTC) and **timeZone**: when the Recording really started. Due dates such as "tomorrow" are resolved from them.
   - **vocabulary**: names and terms as they should be spelled. **eventTitle**: the calendar event's title for a meeting, or remove the field.
   - Fix mistakes in `transcript.txt` only if they would mislead the next reviewer. It is not scored.
3. Set `"reviewed": true`.
4. Copy `gold.json` and `transcript.txt` into `Eval/Fixtures/golden/<fixture>/` and commit them. Copy `audio.m4a` there too; git ignores it. Do not run golden to check your work: running it is a decision step (ADR-0008).
