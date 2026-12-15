# Golden set

Real recordings with reviewed gold Notes. They are used only to decide between Engines, models or prompts (ADR-0008). Tune prompts on `../dev`, never here.

**This folder is public.** Audio, transcripts and gold Notes are committed. So treat golden scores as indicative, and refresh the set with new recordings if results start to look tuned-to.

## Fixture

One folder per fixture, `<kind>-<nn>-<language>`, for example `meeting-07-mixed`:

- `audio.m4a`: the Recording
- `transcript.txt`: written by `eval draft-gold`
- `gold.json`: the gold Note, with `"language"` and `"reviewed"`

Kinds: `memo`, `meeting`, `lecture`. Languages: `en`, `accent` (Vietnamese-accented English), `mixed` (Vietnamese and English). Don't use names or topics in folder names.

## What to record

At least 10 memos and 10 meetings, with 3 or more of each language per kind.

- **Memo** (20 s to 2 min, your voice only): a few to-dos with deadlines ("tomorrow", "Friday", "end of the month"), names, one plain fact. Record in different places.
- **Meeting** (5 to 60 min, real, 2 to 6 people): things you agree to do, things asked of you, things others promise, decisions. Make at least 3 of them 30 minutes or longer. Pick Memo or Meeting on the Watch, not Auto.

## Consent

Everyone besides you must agree, out loud and by name, at the start of the Recording. No agreement means no recording. Don't use a Recording if anyone in it did not agree.

> "I'd like to record this for WristNote, an app I'm building, to test how well it finds action items. OpenAI transcribes it. The audio, transcript and notes will be **published permanently in a public GitHub repository**. Anyone can download them, and they can't be fully removed later. Do you agree?"

> "Mình muốn ghi âm buổi này cho WristNote, ứng dụng mình đang làm, để thử xem nó nhận ra việc cần làm tốt đến đâu. OpenAI sẽ chuyển thành văn bản. File âm thanh, bản chép lời và ghi chú sẽ được **công khai vĩnh viễn trên một kho GitHub công khai**. Ai cũng tải về được và sau này không thể xoá hẳn. Bạn có đồng ý không?"

If someone later asks to be removed: delete the fixture in a new commit, note it on #9 without their name, and tell them that copies in git history cannot be recalled.

## Steps

1. On the iPhone, set WristNote → Privacy → Keep Audio to **Keep**.
2. Export the audio. In Xcode, go to Devices and Simulators → iPhone → WristNote → **Download Container**. The files are in `AppData/Library/Application Support/Audio/<note ID>.m4a`. Copy the one you want to `<fixture>/audio.m4a`.
3. Draft the gold Note:
   ```sh
   swift run --package-path Eval eval draft-gold Eval/Fixtures/golden/<fixture>/audio.m4a --kind meeting --language mixed --env privates/.env
   ```
4. Review `gold.json` against the audio:
   - Items: nothing missing, nothing invented. A commitment is yours; a follow-up is someone else's promise to you.
   - `mustMention`: 1 to 3 distinctive terms, with `a|b` for alternative spellings.
   - `recordedAt` and `timeZone`.
   - `eventTitle` for meetings.

   Then set `"reviewed": true`.
5. Commit the folder. Don't run golden to check your work.
