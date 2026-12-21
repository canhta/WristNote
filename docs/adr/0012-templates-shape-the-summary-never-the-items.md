# Templates shape the summary and its sections, never the Items

Each person, meeting and event needs a different Note. A 1:1 wants concerns and feedback, a stand-up wants blockers, and a lecture wants study notes. The Wearer picks a built-in **Template** or writes their own instructions, and the Note is written with it. Competitors do the same (`docs/research/competitors.md` §6), but none of them guarantees what happens to action items under a custom template, and Otter lets a template switch them off. WristNote's Items feed Reminders, Rules and the Watch, so they must not move.

## Decision

- **What a Template is.** A name, a one-line summary, plain-text instructions (at most 1,000 characters), and up to 8 sections. Each section is a heading of at most 60 characters plus an optional focus line of at most 120. `Template.limited()` cuts to these limits before anything is stored or sent.
- **What it may change.** The Note's sections: which there are, in what order, and what goes in each, with the Wearer's instructions on length, tone and emphasis.
- **What it may not change.** Everything else, apart from which to-do kinds Add to Reminders chooses (ADR-0013). The Items (their kinds, owners, due dates, Evidence and verbatim quotes), the title, the one-liner and the flagged Marks come from extraction, which never sees the Template. A Template also cannot change the Note language (ADR-0010) or add anything the transcript does not say, and it can never make the model read instructions from the transcript.
- **Built-ins.** Default (named Standard), 1:1, Stand-Up, Customer Call, Interview, Lecture / Class, and Brainstorm / Project Review. Each is written natively in English and in Vietnamese. They ship with the app, not as stored data: `NoteKit/BuiltInTemplates.swift`, with their words in `BuiltInTemplates.xcstrings` (#51). Their language is the Wearer's Note language when they chose one, else the app's interface language.
  - Default has no instructions and no sections: the Note is written as it was before Templates.
- **The Wearer's own.** The Wearer writes one, or duplicates a built-in and edits the copy. Built-ins cannot be edited. The editor previews the Template on one of the Wearer's Notes by re-writing it (#76).
- **Precedence, highest first** (`TemplateSettings.resolve`):
  1. Chosen for this Note: on the next-event card, or by re-writing the Note. A Template chosen this way stays with the Note if it is made again.
  2. The Note's Series default (`Series.templateIDName`).
  3. The first Rule, in the Wearer's list order, whose condition matches and whose action is "use Template X" (`RuleAction.useTemplate`).
  4. The default for the Note's Mode.
  5. Default.

  A step naming a Template that no longer exists is passed over.
- **Rules.** A Rule is a condition plus an action: `send(DestinationID)` or `useTemplate(TemplateID)`. Two conditions are new, `eventWord` (a word in the calendar event's title) and `attendee` (a name among the invitees). Both work for either action.
- **When a Template is chosen.** The Template is resolved before the Engine runs, from what is known then: the choice for the event, the Series, the event, and the Mode if the Wearer chose one or a short auto Recording makes it a memo.
  - Once the Note is extracted, the pipeline resolves again with the Mode the Engine classified and the Note's words. That is how a `word` Rule or a Mode default for an auto Recording takes effect. The summary pass runs once, with the Template this second resolution picks, so extraction is never paid for twice.
  - A Template chosen for the Note is never second-guessed.
- **Future Notes only.** Changing a Series default, a Rule or a Mode default never re-writes existing Notes. Only an explicit re-write does.
- **Snapshot.** The Note stores an `AppliedTemplate`: the Template's ID (nil for a one-off), its name, instructions and sections, and the precedence step that chose it. Editing or deleting the Template never changes an existing Note. `AppliedTemplate.isOutdated(comparedWith:)` tells the UI when the Template has changed since, so it can offer a one-tap re-write.
- **Re-writing a Note** (`NotePipeline.rewrite(noteID:with:)`) chooses another Template, or a one-off instruction (`TemplateRewrite.oneOff`, never saved as a Template), for a ready Note. A re-write never changes an Item.
  - It runs the summary pass alone, on the Note's stored transcript and Items: nothing is transcribed or extracted again. Only the sections, the `AppliedTemplate` and the usage change, and the Watch gets the Note with its new sections. Re-writing with Default removes the sections and calls no Engine.
  - Nothing is sent to a Destination again, and nothing is deleted from one. On any failure the Note is unchanged.
- **Prompt contract.** Two calls, two prompts, two schemas.
  - **Extraction** writes every Note's Items, title, one-liner and flagged Marks with `note-extraction.v5` (v3 until #112 added the to-do fields), whatever Template was resolved. `EngineInput` has no Template, so the model cannot see one. Two limits from #77 hold for every Note: the schema holds every `wristText` to 8 words (`pattern`), and a commitment the model gives to a named person or to others becomes their follow-up (a commitment is the Wearer's by definition).
  - **The summary pass** (`Engine.writeSections`, `note-sections.v2`, #102) writes only the sections, from the transcript and the extracted Items, title and one-liner. Its strict schema holds `sections` (`heading`, `text`) and nothing else, so it cannot return an Item. The fixed rules come first. The Template follows in a `<wearer_guidance>` block whose text cannot open or close a tag (`SectionsSchema.guidance`; angle brackets and the tag name are neutralised). A fixed closing paragraph comes last, so the rules, and not the Wearer's text, are the last thing the model reads. The Note language is settled by code before the call, never by the model or the Template: the Wearer's Note language, else the language the extracted title, one-liner and Items are in (`SectionsInput.language`, recognised on the device). The message names it and the closing paragraph names it again. The pass uses the extraction model of the Note's route.
  - **Default** asks for nothing, so it makes no summary pass: a Default Note is exactly the Note extraction writes (`Template.asksForSections`). A Template's sections are the only thing that can differ.
  - A failed summary pass fails the Note as a failed extraction does (retried with backoff, `EngineError`), so a Note never silently loses the Template it was resolved with. The Apple Engine writes no sections yet (#96): its Notes keep the Template's snapshot and have none.
  - #77 tried one extraction prompt, `note-extraction.v4`, that wrote Items and sections together. It was rejected and deleted: on dev it lost Item F1 (62.4% to 58.6%, interval of the difference [-6.7, -1.2]) and Commitment recall (93.6% to 84.6%, [-16.7, -2.5]) against v3 (`Eval/Results/dev-compare-20261218T161721Z.md`), and its gate failed (`Eval/Results/gate-templates-20261218T163505Z.md`). The separate pass keeps Items out of a Template's reach by construction instead of by instruction. Competitors that make action items a template section let a template change or drop them (`docs/research/competitors.md` §6, re-checked for #102).
- **The gate.** `eval gate templates` (ADR-0009) must pass before Templates change Notes, and the commit that lets them cites its record. It keeps every threshold:
  1. Offline: on every dev fixture, the extraction request under each built-in is Default's byte for byte, the Note differs from Default's only in its sections, and Default makes no summary pass. This replaces the no-regression run of #77: a Default Note is the extraction path, so there is nothing to regress.
  2. The judge's held-out agreement, on Items and on template adherence: accuracy at least 0.9, kappa at least 0.8, no language under 0.85.
  3. Each built-in's adherence on the templates set: its sections present, and present and followed, at least 90%.
  4. Zero fixed-rule violations under the adversarial Templates. Their sections must be in the Note language on their own.
- **Storage.** The Wearer's Templates, their Mode defaults and their event choices live in `UserDefaults` under `templates` (`TemplateSettings`), next to the Rules, and do not sync (ADR-0005). The Series default is an attribute of the CloudKit-compatible Series model, and the snapshot is an attribute of the Note. Syncing Templates across the Wearer's devices is a later decision.
- **The Watch.** The recording screen shows the name of the Template the Note will most likely be written with, under the Mode: the predicted Template of the calendar event the Recording falls in, else the default of the Mode (`WatchTemplateNames`). The names travel in WCSession's application context, not `transferUserInfo`: only the latest value matters, so each update replaces the last instead of queueing stale copies, and the Watch reads the latest context when it launches. Notes and their results stay on `transferUserInfo`. The Watch never edits or resolves Templates; the Note is resolved on the iPhone when it is written, so the name shown is a prediction (an auto Recording outside any event is shown as a memo).
- **Preview.** `NotePipeline.preview(noteID:template:)` shows the sections a Template the Wearer may not have saved would write for a ready Note, by the summary pass on its stored transcript and Items. The Note is not changed apart from the call's usage, which is added because it spent the Wearer's key; nothing goes to a Destination or the Watch. After a preview the Wearer chooses "Use for this Note" (a re-write) or "Make default for <Mode>" (`TemplateSettings.modeDefaults`).
- **Privacy.** A Template's text is the Wearer's content: it is never logged (tested in `TemplatePipelineTests`).

## Why not

- **Let a Template switch Items off or rename them.** Reminders, Rules and the Watch read the Items. A Note whose Commitments vanish because of a summary style is a lost promise.
- **Put the Template in the transcript message.** The fixed rules would no longer sit above it, and text from the Wearer would read like part of what was said.
- **One call that writes Items and sections together.** Tried as `note-extraction.v4` (#77): the Template's sections pulled the model's attention from the Items, and nothing but instructions kept a Template from changing them.
- **Let the summary pass also rewrite the title and one-liner.** The title and one-liner feed search, Rules and the Watch like the Items do, and a second writer would make them depend on the Template.
- **Re-write past Notes when a default changes.** It is surprising, it spends the Wearer's key, and it would change Items a Destination already holds.
- **Send re-written Items to Destinations.** The Wearer re-writes to read the Note differently, not to file new reminders. The Wearer can still send the Note on request.
- **Recipes, auto-suggested Templates, Templates from sample notes, sharing.** These are not in this decision. The follow-ups are filed (#78 Automatic Template, #79 Templates from sample notes, #80 sharing Templates as text). Recipe-style separate answers overlap with the Question.

## Consequences

- Every Engine implements `writeSections(_:)` beside `extractNote(from:input:)`. The Apple Engine returns no sections until #96.
- A Note written with a Template costs one more text call than with Default, on the extraction model of its route; a re-write or a preview costs that call alone.
- Eval composes extraction and the summary pass as the app does (`Engine.addingSections`). It scores template adherence and the fixed rules on the templates set, and `eval gate templates` checks offline that no Template reaches extraction (#77, #102, ADR-0009).
