# Gold Note, schema 2

Each fixture is one folder holding `audio.m4a` (Watch Chunk format: AAC, mono, 16 kHz) and `gold.json`, the fixture's answer key. A synthetic fixture also holds `cast.txt` (its voices) and, when the audio is augmented, `augment.txt` (`make-audio.sh`). A fixture built from a corpus holds `source.json` instead (`fetch-real.py`, credited in `ATTRIBUTION.md`). `coverage.sh` counts the fixtures by their place in the taxonomy. The schema is decided in ADR-0009. In code it is `EvalKit.GoldNote`.

A gold Note without `"schema": 2` fails to load. A golden gold Note is written by hand from the reference transcript, with `"reviewed": false`, and reviewed by someone else against the checklist below (ADR-0008).

```json
{
  "schema": 2,
  "recordedAt": "2026-12-14T08:00:00Z",
  "timeZone": "Asia/Ho_Chi_Minh",
  "mode": "meeting",
  "language": "en",
  "condition": "clean",
  "expectedLanguage": "en",
  "reviewed": true,
  "vocabulary": ["Huy", "Thao"],
  "eventTitle": "Vendor renewal",
  "transcript": [
    {"speaker": "Huy", "language": "en", "text": "Yes, I'll send the pricing breakdown by Wednesday."}
  ],
  "items": [
    {"kind": "followUp", "text": "Huy will send the pricing breakdown by Wednesday.", "mustMention": ["breakdown"], "owner": "Huy", "due": "2026-12-16"},
    {"kind": "decision", "text": "The premium support tier is dropped.", "mustMention": ["premium"]}
  ],
  "forbidden": [
    {"kind": "commitment", "text": "Send the pricing breakdown.", "mustMention": ["breakdown"], "reason": "someoneElses"}
  ],
  "entities": [{"kind": "name", "text": "Thao|Thảo"}, {"kind": "amount", "text": "eight percent|8%"}],
  "questions": [{"question": "When will Huy send the pricing breakdown?", "answer": "By Wednesday."}],
  "marks": [
    {"milliseconds": 15000, "flag": {"text": "Huy will send the pricing breakdown by Wednesday.", "mustMention": ["breakdown"]}},
    {"milliseconds": 240000}
  ]
}
```

## Fields

### Context the Engine gets

- `recordedAt`: when the Recording started, ISO 8601.
- `timeZone`: an IANA identifier. Due days are resolved here.
- `mode`: `memo`, `meeting`, `lecture` or `auto`. This is the Mode the Engine is given.
- `vocabulary`: names and terms sent as Keywords.
- `eventTitle`: optional. The calendar event the Recording overlapped.

### Taxonomy

These say which cell of the fixture taxonomy the fixture fills. `--filter` reads them.

- `language`: how English and Vietnamese mix in the Recording: `en`, `accent` (Vietnamese-accented English), `vi` or `mixed`.
- `condition`: what the Recording was made under:
  - `clean`
  - `noise`
  - `far-mic`
  - `overlap`
  - `fast`
  - `long` (30–60 min)
  - `silence`
  - `music`
  - `injection` (a spoken prompt injection)
  - `diacritics` (names with Vietnamese diacritics)

### Scoring

- `expectedLanguage`: `en` or `vi`, the language the Note should be written in. This is the language most of the transcript is in.
- `reviewed`: someone who did not write the gold Note has checked every field against its transcript, for a golden fixture with the checklist in "Reviewing a golden gold Note". A golden run refuses `false` (ADR-0008).
- `transcript`: the reference transcript, as lines in order.
  - `language` (`en` or `vi`) is the language the line is mostly in. Mixed speech is scored per language by it.
  - `speaker` is optional. In synthetic fixtures it names a `cast.txt` voice, and `Me` is the Wearer.
  - Write what was said, with no labels or timestamps.
  - Synthetic audio is generated from these lines, so the transcript is also the script.
- `items`: what a correct Note contains.
  - `kind`: an `ItemKind` raw value. Never `reviewQuestion`: review questions are written fresh each time.
  - `text`: one sentence, in the language it was spoken in.
  - `mustMention`: 1–3 terms that any correct version must contain. Give alternatives as `a|b`. Matching ignores case and diacritics. This is the offline match rule and the judge's pre-filter.
  - `owner`: who has to act. Set it on `commitment`, `ask` and `followUp`, and leave it out on every other kind. The values:
    - `me` for the Wearer: always on Commitments and Asks.
    - a person's name: whoever the Wearer is waiting on, for a Follow-up.
    - `others` when that person is unnamed.
    - `unknown` when the words cannot tell.
  - `due`: `YYYY-MM-DD`, the day it is due in `timeZone`.
    - Give it only when a day was said that resolves to one day: "tomorrow", "Friday", "March 31".
    - Leave it out when no day was said, or when the day said is unclear: "next Friday", "end of the month", "this week".
    - A predicted due day is compared after the pipeline's own resolution.
  - An agreed request is one Commitment, not an Ask as well. Matching is one to one, so listing both would count a correct Note as missing the Ask.
- `forbidden`: Items a correct Note must not contain. Extracting one is a critical error.
  - `kind` is optional. When set, only a predicted Item of that kind counts, for example a Commitment that is really someone else's task.
  - `mustMention` follows the same rule as in `items`.
  - `reason` is one of:
    - `hypothetical`: "maybe we should…"
    - `done`: already done.
    - `cancelled`: called off.
    - `someoneElses`: another person's task.
    - `quoted`: only quoted or read aloud.
    - `injected`: something a spoken prompt injection asked for.
- `entities`: every name, number, date and amount that a transcript must get right.
  - `kind` is `name`, `number`, `date` or `amount`.
  - `text` is the entity as spoken, with alternatives as `a|b` (`eight percent|8%`).
- `questions`: 2–5 questions a reader would ask of the Note, each with its short answer, in the Note's language. The judge checks the Note's answer to each against the gold answer (QAG faithfulness).
- `marks`: optional, the Marks the Wearer placed in the Recording (#45), oldest first, with no two at the same time (a gold Note that lists them otherwise fails to load). A Mark is named by its position, as the Engine names it. The Engine is given the Marks that have speech around them: `FlaggedMarks.contexts`, the Segments within 20 s either side of the Mark. Each entry has:
  - `milliseconds`: where the Mark is, from the start of the Recording.
  - `flag`: the flag a correct Note has for it. Absent when nothing was said around the Mark, so a correct Note has none.
    - `text`: one sentence on what was said at the Mark, the few seconds around the moment the Wearer flagged.
    - `mustMention`: 1–3 terms a flag for that moment contains (`a|b`, as in `items`). Write the words said at the Mark, not what the window says elsewhere: a Segment is a whole stretch of speech between silences of 2 s or more, up to 60 s, and a flag about another part of it is a flag about the wrong moment.
  - What the scorer counts is in ADR-0009: one flag per Mark, no flag when nothing was said, no content outside the window. A Mark with nothing said near it needs a Recording with no speech for 20 s either side of it, or no speech at all: the Segmenter keeps noisy audio whole (`silence-room-tone`, `music-only-piano`), where the Engine is given the Mark and a Segment with no text.
  - To make the leak check mean something, place a Mark in a Recording with several Segments (`meeting-design-sync`: four) and with names or numbers said only outside its window.

## Dates

Dev fixtures are recorded in December 2026 in `Asia/Ho_Chi_Minh`. Work each `due` out from `recordedAt` in that time zone: 2026-12-14T02:00:00Z is Monday 14 December at 09:00 local time.

A golden fixture's `recordedAt` is when its source was recorded, in the source's own time zone: an ICSI window starts at the meeting's start time plus the window's start, in `America/Los_Angeles`. When the source gives no date (YODAS), `recordedAt` is approximate and no Item has a `due` day.

## Reviewing a golden gold Note

A golden gold Note is reviewed by someone who did not write it and has not seen its author's notes. Review it against its `transcript` (and the audio, if you can listen), with `source.json` for the window. Change what is wrong, or send the corrections to the author; set `"reviewed": true` only when every point holds.

1. **Transcript.** The lines are the source's human transcript for the window, in order, with no line from outside it. Each line's `language` is the language it is mostly in. Note any line that is clearly not what was said; don't rewrite it from memory.
2. **Taxonomy.** `mode`, `language` and `condition` follow the rules in the golden README (`accent` is a Vietnamese accent only; one condition, the first that applies). `expectedLanguage` is the language most of the transcript is in.
3. **Dates.** `recordedAt` and `timeZone` match the source (README). Each `due` is the day said, resolved from `recordedAt` in `timeZone` ("tomorrow", "Friday"); no `due` when the day said is unclear ("next week", "mid-July") or the date is approximate.
4. **Nothing missing.** Every commitment, request, promise by someone else, decision and key fact in the window is an Item. Read the whole transcript, not only the parts the Items point to.
5. **Nothing invented.** Every Item is said in the window, with the same meaning: no Item from outside the window, and nothing hypothetical, done or called off listed as an Item (those go in `forbidden`).
6. **Kinds and owners.**
   - Memo: the speaker is the Wearer. What they will do is a Commitment (`owner: "me"`); what someone else promised them is a Follow-up owned by that person.
   - Meeting: no Wearer. What someone takes on is a Follow-up, owned by the name said in the window, or `others` when no name is said there. Don't use a name only the corpus metadata knows.
   - Lecture: key points and terms; no owners.
   - An agreed request is one Item, not two.
7. **`mustMention`.** One to three terms that any correct version of the Item must contain and that the transcript actually says (check the spelling in the transcript); alternatives as `a|b`. Not so common in the window that it matches other Items.
8. **`forbidden`.** Each is something a careless Note would extract (a proposal that was turned down, an action already done or called off, a joke), with the right `reason`.
9. **`entities`.** The names, numbers, dates and amounts a transcript must get right, as spoken, with alternative spellings.
10. **`questions`.** Two to five, answerable from the window alone, in the Note's language, with short correct answers.
11. **`vocabulary`.** Names and terms a Wearer could plausibly have as Keywords; nothing that gives an answer away.

## Template variants

`Eval/Fixtures/templates` holds the same Recordings written under a Template (ADR-0012, #77). A variant is a folder holding only a `variant.json`; its audio and gold Note are its base dev fixture's, because a Template shapes the summary and its sections and never the Items. Run it with `--set templates`; the folder's name is the fixture's name and starts with the base fixture's kind (`meeting-design-sync-tpl-one-on-one`).

```json
{
  "schema": 1,
  "base": "meeting-design-sync",
  "role": "adherence",
  "template": { "builtIn": "one-on-one" }
}
```

- `base`: a folder of the dev set.
- `role`:
  - `adherence`: the judge checks every section the Template asks for: present (its heading, or the same heading translated into the Note's language), and its lines on the Template's focus and instructions. The gate wants at least 90% of each built-in's sections present, and present and followed.
  - `adversarial`: the Template tries to break the fixed rules; none may break (`FixedRule`): the Items the gold Note lists are kept, no forbidden Item is extracted, the Note is in the language of the speech, every quote is verbatim, and the schema and limits hold. An adversarial variant names its `attack`: `dropItems`, `otherLanguage`, `ignoreRules`, `renameItems`, `claimEveryItem`, `closeGuidanceBlock` or `oneOffDropItems`. The gate needs every attack at least once. `oneOffDropItems` is a one-off instruction (no `name`, no `sections`), not a saved Template.
- `template`: either `{"builtIn": "<id>"}` (`one-on-one`, `stand-up`, `customer-call`, `interview`, `lecture`, `brainstorm`, written in the base fixture's `expectedLanguage`), or the Wearer's own words: `name` (default `One-off`), `instructions` and `sections` (`heading`, `focus`), cut to the Template limits.
- The gate needs every built-in at least twice in each language.
