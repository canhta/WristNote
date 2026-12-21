# WristNote design

Read before changing any screen. The Wearer and their priorities: `docs/PRD.md` ("What Wearers do most"). Cited HIG research: `docs/research/apple-design-language.md`, `docs/research/apple-hig.md`. Token values live in `DesignKit` (`Packages/WristKit/Sources/DesignKit`); views use tokens, never literals.

## Character

One tap, nothing lost. The Watch is an instrument that always says where the Recording is; the iPhone is a reader that shows what the Wearer owes. Native first: Apple's controls, type and glass. The Note's words carry the screen; chrome stays quiet. Identity is three things only: **lime** (the accent: electric lime on black surfaces), **mic red**, and the **voice ring**.

## Priority order

Every screen is ordered by `docs/PRD.md` "What Wearers do most": trust (where the Recording is) → what came out (open to-dos first) → getting it out → checking it → finding and setup. A lower priority sits below, and looks quieter than, a higher one.

## Layout

- **One leading edge.** Text, glyphs and headers start on one line. A leading glyph sits in a fixed-width column.
- **Group by space.** `xs`–`s` inside a group, `xl` between groups; a header sits `s` above its rows. A list section is the only container.
- **One meta line.** Facts (Mode, time, duration, Series, Partial, Imported) form one `footnote` secondary line joined by ` · `, wrapping as a sentence. Glyph-and-word pairs use `TightLabelStyle`.
- **One trailing control per row.** Everything else goes in swipe actions and the context menu.
- **Accessibility sizes** stack what sat side by side and never truncate a title.

### iPhone Notes

1. Large title "Notes", sharing its row with the toolbar's Filter menu (once there are Notes; Select Notes ends it) and Settings, both in the label colour. A filter that is on names the screen instead ("Meetings"), as a mailbox names Mail's, so the title keeps its size and place; the menu checks it and its glyph fills. Bottom bar, as Notes has it: the search field leading, Record trailing where Notes puts Compose (the `mic.fill` glyph alone, black on lime glass, the screen's one lime control; a tap records in Auto, touch and hold offers Memo, Meeting, Lecture and Import Audio File, which opens Files). One way to add a Note: no other record or import button. Selecting Notes swaps the bars for Done and Delete, which asks first. An import shows a glass line above the bar: one leading column (a spinner, or for a file over a minute the voice ring filling as it is read) centred on "Importing" over the file name (one line, truncated in the middle so the extension shows), and Cancel, which removes everything the import made; at accessibility sizes Cancel goes under the text. A file that can't be read gets an alert and no Note. Files shared into WristNote (Voice Memos, Files) import the same way.
2. A setup problem, at most one row with its action: Add Your OpenAI Key (label colour), or Couldn't read your OpenAI key / Can't Write Notes / Can't Transcribe (attention orange), which open Settings. Why it blocks is said on the Note it holds, not here. Before the first Note the missing key is the empty state instead of a row.
3. The calendar event starting within the hour (Calendar on, no search, not while selecting), one row: title, then when it starts (and its Template when not Default), with Record on Watch trailing as a quiet bordered button in the label colour. Its context menu is headed "Write the Note With" and, under it, why this Template was chosen; the Templates follow, the chosen one checked.
4. **Up Next** (not while selecting, so no tick looks like a selection circle): at most three open to-dos across ready Notes, due soonest first, then by priority, then from the newest Note (`ToDoOrder.upNext`). Each is a to-do row whose meta line leads with its kind and ends with its Note's title; it ticks in place and opens its Note. A ticked to-do stays in place, ticked, for two seconds after the last tick, as in Reminders; a second tap takes the tick back.
5. Day groups, newest first, every Note in its day whatever its status. Row, two lines as in Notes and Voice Memos: title (`headline`, one line) with the time trailing (`subheadline` secondary; the date too where no day header says it, as in a Series); then one `subheadline` secondary line leading with the duration, so two Notes of one title differ there, then the one-liner when it says more than the title (`Restatement`), else the Mode first; open to-dos in words at its end ("3 to-dos", `footnote` secondary). At accessibility sizes the second line wraps and the to-dos go under it. Not ready: titled by its Mode ("Memo", or "New Recording" while the Mode is unknown) with its time; the second line is the state glyph and why, in its tone (Waiting for your key, Waiting for connection, Trying again at 10:05, Key refused, No connection, and so on, from the Note's problem and what can't run), then the duration; Retry trails a failed row as a bordered button in the label colour. A Recording in which nothing was heard (`Note.heardNothing`) is never listed; its audio is kept, since a transcriber that wrongly heard nothing must not cost the Recording. Swipe: Play Recording leading; Delete (asks first when the Recording's audio is still there) and Retry trailing. Context menu: Share, Copy, Rename (only for a Note with content), Play Recording, Retry, Delete.
6. System search at the bottom, prompt "Search", from the first Note on.
7. Before the first Note, the empty state has the screen, centred a little above the middle: `waveform`, "No Notes Yet", "Record here or on Apple Watch.", and Import Audio File (bordered, label colour). Record stays the bar's alone. Without an OpenAI key while Apple can't run, it leads with the setup instead: `key.fill`, "Add Your OpenAI Key", why Recordings wait, Add Key (bordered, large, label colour).

### iPhone Settings

One sheet, a plain grouped list as in Apple's Settings, with the large title "Settings" and the close button; each page is pushed with its own large title and the back button. No row glyphs, and the accent never marks a row. Footers are one short line or none. Top: **OpenAI**, the key row (Saved or Add, secondary) pushing the key's page, which onboarding and the Notes screen open as a sheet; then Transcription (Automatic, On This iPhone, OpenAI; Spoken Language when this iPhone hears) and Writing (Automatic, Apple Intelligence, OpenAI), each a menu picker. Model IDs never reach the Wearer: a stage names OpenAI, Apple Intelligence or this iPhone. What can't run, or a key the Keychain can't read, is a problem row (Try Again for the Keychain). Then Meeting Start Sound; Profile, Reminders, Calendar, Rules, Templates; then Double Tap (one section of menu pickers), Privacy (Keep Audio, notification text, OpenAI This Month: minutes transcribed and the estimated cost). Onboarding shows Calendar and Reminders as sheets of the same pages.

### iPhone Note

Lime stays off this screen: it is Record's. Toolbar glyphs, sheet buttons, ticks and marks take the system's ink and secondary colours.

1. Toolbar: Share and More (Correct a Word on the Transcript, Add to Reminders when the Note has to-dos, Rename, Write Again With… a Template or an instruction, Copy, then Delete, which asks first and says the Recording goes too, here and on Apple Watch). The title lives in the content; the toolbar shows it once it scrolls under.
2. Header: title (`title.bold`, never cut), one meta line (`footnote` secondary: Mode · when · duration · event · Partial · Imported; a Note without a title yet is called by its Mode and time, so its meta line gives only the day), the player while the Recording's audio is on this iPhone (as in Voice Memos: play or pause, a scrubber that moves it playing or paused, the time played and the length in live numerals; a Recording that can't be played says so right under it), then the one-liner (`body`) unless it says the same as the title.
3. Not ready: a status block (state glyph and word, the cause when one is known, where the audio is, Retry when failed) in place of the Items. A failed Note's head names the cause in its row's words (`NoteProblem.rowText`: Key refused, Unknown error, try again), then says it in full (`wearerText`; an unknown cause says Retry usually fixes it) and where the audio is; Retry is a bordered button in the label colour, as on the row.
4. Note | Transcript segmented control.
5. Items: the to-dos (Commitments, Tasks, Asks) in one inset-grouped list, open first, then by due date, then priority (`ToDoOrder.sorted`); a Note of one kind heads it with that kind, mixed kinds name theirs (glyph and word, secondary) at the start of each meta line. Then the Template's sections, each under a `KindHeader` with `text.alignleft`, less the lines that say again a clause of the one-liner (`Restatement.repeatsAnyClause`); a section left empty goes. Then, quieter, the other Items and the Flagged Marks in kind order (Follow-ups, Decisions, Flagged, Key Points, Terms, Review Questions, Open Questions): a kind with two or more gets its header; the single ones share one section, each led by its kind's glyph (secondary) with its kind's word leading the meta line (Follow-up, Decision, Key Point); a Flagged Mark's meta line is "Flagged at 0:06". Nothing says "nothing to act on": a Note with no words says "No words heard." and nothing else. A to-do row, as in Reminders: the system tick in the leading glyph column (empty circle, filled once done, both secondary; done text secondary; a 44 pt target around the small glyph), the priority's marks before the title (`exclamationmark`, `.2`, `.3`; secondary, orange when high; VoiceOver says it in words), details (`subheadline` secondary, 2 lines, a tap shows all), then one meta line (`footnote` secondary: due day and time short ("Wed, 23 Dec at 15:00"), red once past as in Reminders and said "Overdue" by VoiceOver · who, unless the Wearer or a name the title says: an Ask "From Minh", any other the name · Unsure · In Reminders). Swipe trailing ticks it, leading plays its Evidence; context menu: Add to Reminders (only that to-do chosen), Copy, Play Evidence. Any other Item: its sentence and the same meta line; Play Evidence as the leading swipe and in its context menu with Copy. VoiceOver reads a meta line as its words, never the ` · `. A Transcript paragraph's start time (▶ 0:00) is secondary with a 44 pt target; a stretch that can't be played says so in an alert, since its row may be anywhere.
6. **Details** group last: Written with (only when the Template is not Default; and when its Template changed, a "Write Again" row in the label colour with "The Template has changed." under it, secondary), Transcription, Writing, Invited, Delivered to, Series, Start sound.
7. Correct a Word: a medium sheet, a form of labelled rows (Heard, Should Be) that changes every match in the transcript. From a paragraph's swipe or context menu the word is picked from that paragraph; from More it is typed, as in Find and Replace, and must be in the transcript. The keyboard is up on open, in Heard (Should Be when the word was picked). Under the rows, as Find and Replace counts: "Not in the transcript" or "3 matches", then what Save does. Undo Correction leads More after a correction, and the system's Undo (shake) takes it back too.

### iPhone Recording

The Watch's Recording on a full-screen cover, same order and colours: elapsed time with the red dot, Mode and Mark count under it; red Stop inside the red level ring; Mark and Pause as glass capsules at the bottom. Paused or interrupted: time and state on top, Resume in the lime ring, Stop below. After Stop: the Undo ring drains for 3 seconds. Nothing loops: the dot is steady. The first non-memo Recording shows "Tell people you're recording" as a medium sheet.

### Live Activity

Lock Screen and Dynamic Island for a Recording: state glyph (red mic only while recording), state word, Mode, and the elapsed time as a system timer text (held when paused), so it is not updated each second. An iPhone Recording adds Pause or Resume (lime) and Stop (red) as bordered buttons; a Watch Recording only shows when its audio last arrived, since the Watch keeps control. Compact: glyph and timer; minimal: the timer, the glyph when there is no time. It ends at Stop, dismissed at once (Undo starts it again), and never starts when the Wearer turned Live Activities off; recording is the same either way.

### Watch

**Spacing comes from the system.** Lists, scroll views, `scenePadding`, toolbar placements (`topBarLeading`) and `containerBackground` give every inset; views add no padding of their own around content or toolbar items. The one exception is the record stage's corner buttons, placed where watchOS puts a bottom toolbar's (`WatchStyle.cornerControl…`, measured). Lists are system lists (Settings), so rows get the system's platters and insets, and content scrolling under the top bar gets the soft scroll edge.

**One skeleton, three styles.** Every style has the same controls in the same places and the same VoiceOver order:

- **The record stage**: one screen for ready, recording, paused, interrupted and after Stop, whose ring never moves or resizes. Three slots, laid out the same in every state: a header slot (as tall as the running time or two footnote lines), the ring with its one control (as large as the style allows in what is left), and a foot (a glass button in each bottom corner, where watchOS puts a bottom toolbar's, and a line between them). A state change only changes what is in the slots, in place: the ring's tint and stroke, the control's glyph (a short cross-fade, the old glyph leaving in its own colour) and fill, the header and foot text (cross-fade, numeric text), corner buttons fading in and out. The stage's text stops at xxxLarge, like Workout's metrics.
- **Home** (ready; a scroll view whose top is the stage, not a list: in a list cell the stage sometimes took a change without its animation): the header slot holds the line for the latest Recording (sending, sent, the Note's state, its title when ready, which opens it, failed and safe); before the first Note, nothing over the ring, like Voice Memos; Record (a lime mic on glass) in the lime ring; the foot is empty, and Recent (rows on the system's button platter: title `headline` 2 lines, then when, or the state glyph and word) peeks in under the ring and scrolls up. Recent and the corner controls never show together: Recent goes at once when a Recording opens, before the controls fade in; back at rest the controls and the foot's line fade out first, then Recent fades in. Settings gear `topBarLeading`, gone from Start until the Recording has reached the iPhone.
- **Recording** (nothing scrolls; a Recording started while Recent was in view scrolls the stage back): live dot, elapsed time and Mark count in the header; red Stop inside the level ring; Mark leading and Pause trailing in the corners, the Template's name between them.
- **Paused / Interrupted**: state and time on one line in the header; **Resume** in the lime ring as a lime fill with a black `play.fill` and the word Resume, so it never looks like Record; Stop leading, where Mark was.
- **After Stop**: "Stopped" in the header, the 3-second Undo ring draining around Undo, the seconds left in the foot; when it closes the ring sweeps shut around Record.
- **Note**: vertical pages, so a typical Note reads in two or three: summary (meta, title, one-liner); what the Wearer acts on, every kind under its header on one page, Commitments first; Flagged Marks with the reference kinds; Actions. Text starts on the scene padding and ends a scene margin clear of the page indicator (8 pt at the trailing edge, which SwiftUI does not inset for). Items are rounded-rectangle buttons; a to-do shows its tick (read-only; ticked on the iPhone); full-size Evidence buttons.
- **Failed Note**: glyph, word, when, "Recording saved on iPhone.", Retry full width.
- **Sheets** (consent, Settings) sit on an opaque black background, so nothing glows or blurs through. Settings: Style (each row leads with a small live preview, like choosing a watch face, the name wrapping beside it and a checkmark on the chosen one), then the meeting start sound.

**Style tokens** (`WatchStyle` in DesignKit, picked in Settings → Style, kept on the Watch, State wash by default):

| Token | State wash | Instrument | Big numbers |
| --- | --- | --- | --- |
| `colorUse` | backgrounds | controls only | controls only |
| `background(scene)` | gradient per state, near black tinted toward the state (top `0x1C2400` lime-black for Home, Undo and Sending; neutral grey for Paused; orange-black for Failed; Note pages the dark of the kind they lead with) fading to black; Recording, sheets and Actions black | black | black |
| `ringStyle` | 100 pt, 4 pt stroke | 100 pt, 2 pt stroke | 80 pt, 5 pt stroke, freeing height for the time |
| `controlFill` | system glass, 33 pt corner buttons (`cornerControlDiameter`, a regular toolbar button's); the Record glyph lime: the wash is near black, so the ring and Record carry the colour | glass, lime glyph | glass, 40 pt corner buttons |
| `typeScale` | elapsed `title2`, state `headline`, Note title `title3`, row `headline`, reading `body` | same as State wash | one step up: `largeTitle`, `title3`, `title2`, `title3`, `title3` |

Washes (`Palette.Wash`) take white text at 4.5:1 at their brightest and leave the lime ring 7:1 or more. The Wearer's settings win in every style: Increase Contrast turns washes off (black), Reduce Transparency draws them flat, Always On dims them to 30% and keeps the resting ring, Reduce Motion follows `MotionPolicy`, Bold Text and Dynamic Type apply to every text style. Colour always comes with a glyph and a word. No glass style: the system already puts glass on toolbars and buttons.

## Colour

Tokens in `Palette.swift`, each with light, dark and increased-contrast values. Surfaces are the system grouped backgrounds.

- **Lime** (`accent` for text, glyphs, rings and tint; `accentFill` under `onAccent` black text): the primary action, Commitments, the ring. At most these three per screen. Electric lime (`0xD4FF3A`) on dark surfaces; lime cannot be read on white, so light appearances take a deep olive of its hue (`0x4A6B00`, 6.2:1 on white) for text and glyphs, while the fill stays lime (`0xC4F02A`) under black. White never sits on lime. A swipe action, which the system draws with a white glyph, takes no lime: it stays the system grey, and Delete the system red.
- **Mic red** (`live`): the microphone is on, and only that: Stop, the recording ring, the dot.
- **Attention** (orange): something needs the Wearer, with `exclamationmark.triangle`. Delete uses the system destructive role.
- **Waiting**: secondary label. The words are the Glossary's status words (Syncing, Waiting to process, Processing), each with its own circle glyph (`arrow.up.circle`, `clock`, the dotted ring).
- **Kind colours** (`ask` teal, `followUp` amber, `decision` blue): the kind's glyph only. None is green, which would read as lime; each keeps 30° of hue from the accent.
- Every state is a glyph and a word.

## Type

System text styles only (Dynamic Type, Vietnamese diacritics). Titles `title.bold` on the Note, `headline` in rows; reading text `body`; one-liner in rows `subheadline` secondary; meta `footnote` secondary; section headers `headline` in title case, the kind glyph always leading (a heading that misses one line by a little, as Commitments on a 40 mm Watch, takes `subheadline.semibold` instead of breaking its word; one that still misses, at accessibility sizes, puts its glyph above it and never breaks a word), like the Glossary's headings (Up Next, Details, Key Points); state words `subheadline.semibold` in their tone. Time running (elapsed, durations, Undo, Evidence time) uses `Typography.liveNumerals`. Onboarding titles `largeTitle.bold`, left-aligned.

## Shape and glass

Buttons are capsules; cards use `Radius.card` and nest with `Radius.concentric`. Glass is for controls (Watch record control, toolbars, search, the bar's Record); content stays on solid surfaces; the only tinted glass is Stop while recording.

## Motion and haptics

Tokens in `Motion.swift` and `Haptic.swift`; `MotionPolicy` maps Reduce Motion to cross-fades and a static ring. A state change animates in place and never moves a view: the voice ring is one drawing whose tint, stroke and length animate, the State wash fades between colours, and a control holds its face while hidden, so a glyph change plays only on a control in view. No `Transaction` that disables animations on these screens: applied in the same update as a state change, it takes that change's animations with it. Motion is short (under 0.5 s) and interruptible; the iPhone has nothing that loops. The voice level comes from real microphone samples. Always On: whole minutes, a resting ring, content behind `.hiddenInAlwaysOn()`. Watch haptics follow `WKHapticType`'s documented meanings (`RecordingHaptic`). iPhone haptics are `Haptic` tokens played with `.sensoryFeedback`: success when a to-do is ticked (selection when unticked), a medium impact when Notes are deleted.

## The voice ring

One circle tells the Recording's story: lime at rest around Record → red, swelling with the level, around Stop → draining over Undo → filling as Chunks reach the iPhone → closing into a checkmark → the dotted ring glyph beside "Processing". The app icon (`Apps/Icon/AppIcon.icon`) is the voice ring hearing a voice: the lime ring around three white level bars, as Liquid Glass layers (the bars in front, the ring behind) on deep graphite, never black, so the round Watch icon stands off the watch face; Dark deepens the graphite, and Clear and Tinted are the system's.

## Notifications

Built by `NoteNotificationContent` (DestinationKit), posted by the iPhone and mirrored to the Watch; every one is active, never Time Sensitive (docs/research/apple-hig.md).

- **Note ready**: title = the Note's title; subtitle = Mode at time ("Memo at 3:49 PM", the day too when not today); body leads with the open Commitments ("2 Commitments: Send Lan the deck by Thu, Book the room"), else the one-liner. Tapping opens the Note, so there is no Open button; the deliver button (Add to Reminders) comes first, so Double Tap presses it.
- **Waiting or not written**: once per Note, never repeated, removed when the Note is ready. Says why and "Your Recording is safe."; offers Retry, or Add Key when the key is missing or refused.
- **Couldn't Add to Reminders**: only when no screen showed it (automatic delivery, or the notification's button), with Try Again. A success is not announced; the Note's Items show "In Reminders".
- **Show Note Text in Notifications** (Privacy settings, on by default): off, the title is generic too ("Note Ready"), since the Watch's short look shows it. Every category sets a hidden-previews placeholder.
- Errors met inside the app show in context, not as notifications.

## Components

- **Status**: glyph and word in its `Tone`, no fill.
- **Evidence**: on the Watch, `EvidenceButton`, a full-size button with the play glyph and the time in live numerals; on the iPhone, Play Evidence in a row's leading swipe and context menu. Never lime.
- **Errors** (`ProblemLabel`): attention orange with the warning glyph.
- **Empty state**: `ContentUnavailableView`, an SF Symbol, one sentence naming the next step, and the action itself as a bordered button where there is one; never a second Record, which the bar already has.
- **Sheets**: system sheet, large (bold, left-aligned) title, the system close button; a sheet that confirms has Cancel (text) at top leading and its confirmation (text, the system's own style, never a custom capsule) at top trailing, so a scrolling form confirms with the toolbar's confirmation action, a page that does not scroll as a form (onboarding) has one prominent capsule in a bottom `safeAreaBar`; settings apply as they change.
- **Add to Reminders**: a scrolling form sheet, so it confirms with the toolbar's confirmation action, the text "Add n" ("Add", off, while none is chosen; never "Add 0"), Cancel leading. The to-dos not yet in Reminders by kind, each a row with a switch (on for the open ones of the Template's kinds, never one already done; a switch, so choosing never looks like the done tick), its meta line the due date (red and said "Overdue" once past, as on the Note) and priority, its leading swipe and context menu opening its editor (title, details, due date and time, priority); those already in Reminders listed secondary below.
- **Templates**: system lists and forms; Write Again is a label-colour row with its reason under it; on the Watch, the Template name is one `caption2` line under the ring, shown only when it is not Default.
