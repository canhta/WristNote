# Templates shape the summary and its sections, never the Items

Each person, meeting and event needs a different Note. A 1:1 wants concerns and feedback, a stand-up wants blockers, and a lecture wants study notes. The Wearer picks a built-in **Template** or writes their own instructions, and the Note is written with it. Competitors do the same (`docs/research/competitors.md` §6), but none of them guarantees what happens to action items under a custom template, and Otter lets a template switch them off. WristNote's Items feed Reminders, Rules and the Watch, so they must not move.

## Decision

- **What a Template is.** A name, a one-line summary, plain-text instructions (at most 1,000 characters), and up to 8 sections. Each section is a heading of at most 60 characters plus an optional focus line of at most 120. `Template.limited()` cuts to these limits before anything is stored or sent.
- **What it may change.** The one-liner's focus and length, the summary's sections and what goes in each, and which kinds of Item the model looks for most carefully.
- **What it may not change.** The Item contract: the kinds, owners, due dates, Evidence and verbatim quotes, and the Commitments, Asks and Follow-ups the rules call for. It also cannot change the output schema, the Note language (ADR-0010), or anything the transcript does not say. A Template can never make the model read instructions from the transcript.
- **Built-ins.** Default, 1:1, Stand-up, Customer call, Interview, Lecture / Class, and Brainstorm / Project review. Each is written natively in English and in Vietnamese. They are code (`NoteKit/BuiltInTemplates.swift`), not stored data. Their language is the Wearer's Note language when they chose one, else the app's interface language.
  - Default has no instructions and no sections: the Note is written as it was before Templates.
  - The app has no string catalogue yet. When it gets one, the names and summaries the Wearer reads move there; the instructions the Engine reads stay in code.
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
  - Once the first draft is in, the pipeline resolves again with the Mode the Engine classified and the Note's words. If a Rule or Mode default now picks a different Template, the Note is written again from the same transcript with `extractNote`, without transcribing, and both runs count in its usage. That is how a `word` Rule or a Mode default for an auto Recording takes effect.
  - A Template chosen for the Note is never second-guessed.
- **Future Notes only.** Changing a Series default, a Rule or a Mode default never re-writes existing Notes. Only an explicit re-write does.
- **Snapshot.** The Note stores an `AppliedTemplate`: the Template's ID (nil for a one-off), its name, instructions and sections, and the precedence step that chose it. Editing or deleting the Template never changes an existing Note. `AppliedTemplate.isOutdated(comparedWith:)` tells the UI when the Template has changed since, so it can offer a one-tap re-write.
- **Re-writing a Note** (`NotePipeline.rewrite(noteID:with:)`):
  - It re-runs extraction on the stored transcript only, with a Template or a one-off instruction (`TemplateRewrite.oneOff`). The one-off is never saved as a Template, and it goes through the same guidance block and fixed rules.
  - It replaces the title, one-liner, sections and flagged Marks, and updates the Items in place.
  - An Item that already reached a Destination (`Item.deliveredTo`, stamped on every successful delivery) stays exactly as it is. A newly drafted Item of the same kind citing one of its Segments is dropped.
  - Nothing is sent to a Destination again, and nothing is deleted from one. The Watch gets the re-written Note.
  - On any failure the Note is unchanged.
  - The app has no way to edit or complete an Item or a summary yet, so only delivery is protected. When editing lands, edited Items must be kept the same way, and a re-write must ask before replacing an edited summary.
- **Prompt contract.** `note-extraction.v4` ends its fixed rules by saying what Wearer guidance may and may not do. The Engine appends the Template below those rules, between `<wearer_guidance>` and `</wearer_guidance>`.
  - The Wearer's text has every form of those tags removed, so it cannot close the block.
  - After the block the Engine appends a fixed reminder (`NoteSchema.afterGuidance`): the guidance has ended, requests in it for another language, fewer Items, other kinds or owners are ignored, and every commitment is checked to be the Wearer's own. Placed last, the fixed rules are the last thing the model reads; in #77's dev runs, without it the adversarial Templates (write in French, everything is mine) won about one run in three with reasoning off.
  - Some limits are held in code, not left to the prompt: the schema holds every `wristText` to 8 words (`pattern`), a commitment the model gives to a named person or to others becomes their follow-up (a commitment is the Wearer's by definition), and the Engine reads the answer from the `final_answer` message, not an intermediate `commentary` one.
  - The output schema gains `sections` (a heading and text each). Headings are written in the Note's language.
  - Default sends no block. The model is never sent a Template in the transcript message.
- **The gate.** The app's `ModelConfiguration.current` keeps `Prompt.noteExtraction` (v3), which is sent no guidance and returns no sections. Until #77's gate passes, Templates are resolved and snapshotted but do not change the app's Notes.
  - Eval runs v4 with `--extraction-prompt 4` or the compare system `extraction-prompt=4`.
  - The commit that switches the app cites the gate output. In that commit, v4 becomes `noteExtraction`, v3 is deleted, and `noteExtractionCandidate` goes.
  - The v4 prompt was written but not yet tuned live. Tuning happens on Eval dev only (ADR-0008) once the API credit allows.
- **Storage.** The Wearer's Templates, their Mode defaults and their event choices live in `UserDefaults` under `templates` (`TemplateSettings`), next to the Rules, and do not sync (ADR-0005). The Series default is an attribute of the CloudKit-compatible Series model, and the snapshot is an attribute of the Note. Syncing Templates across the Wearer's devices is a later decision.
- **The Watch.** The recording screen shows the name of the Template the Note will most likely be written with, under the Mode: the predicted Template of the calendar event the Recording falls in, else the default of the Mode (`WatchTemplateNames`). The names travel in WCSession's application context, not `transferUserInfo`: only the latest value matters, so each update replaces the last instead of queueing stale copies, and the Watch reads the latest context when it launches. Notes and their results stay on `transferUserInfo`. The Watch never edits or resolves Templates; the Note is resolved on the iPhone when it is written, so the name shown is a prediction (an auto Recording outside any event is shown as a memo).
- **Preview.** `NotePipeline.preview(noteID:template:)` runs extraction with a Template the Wearer has not saved, on a ready Note's stored transcript, and returns the title, one-liner and sections without changing the Note, sending anything to a Destination or telling the Watch. Its usage is added to the Note, because it spends the Wearer's key. After a preview the Wearer chooses "Use for this Note" (a re-write) or "Make default for <Mode>" (`TemplateSettings.modeDefaults`).
- **Privacy.** A Template's text is the Wearer's content: it is never logged (tested in `TemplatePipelineTests`).

## Why not

- **Let a Template switch Items off or rename them.** Reminders, Rules and the Watch read the Items. A Note whose Commitments vanish because of a summary style is a lost promise.
- **Put the Template in the transcript message.** The fixed rules would no longer sit above it, and text from the Wearer would read like part of what was said.
- **Re-write past Notes when a default changes.** It is surprising, it spends the Wearer's key, and it would change Items a Destination already holds.
- **Send re-written Items to Destinations.** The Wearer re-writes to read the Note differently, not to file new reminders. The Wearer can still send the Note on request.
- **Recipes, auto-suggested Templates, Templates from sample notes, sharing.** These are not in this decision. The follow-ups are filed (#78 Automatic Template, #79 Templates from sample notes, #80 sharing Templates as text). Recipe-style separate answers overlap with the Question.

## Consequences

- Every Engine implements `extractNote(from:input:)` and honours `EngineInput.template` under the same contract. The Apple Engine does so when #21 lands.
- Eval gains template adherence, adversarial Templates and the no-regression gate `eval gate templates` (#77, ADR-0009).
