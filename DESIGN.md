# WristNote design

Read before changing any screen. The Wearer and their priorities: `docs/PRD.md` ("What Wearers do most"). Cited HIG research: `docs/research/apple-design-language.md`, `docs/research/apple-hig.md`. Token values live in `DesignKit` (`Packages/WristKit/Sources/DesignKit`); views use tokens, never literals.

## Character

One tap, nothing lost. The Watch is an instrument that always says where the Recording is; the iPhone is a reader that shows what the Wearer owes. Native first: Apple's controls, type and glass. The Note's words carry the screen; chrome stays quiet. Identity is three things only: **ink** (the accent), **mic red**, and the **voice ring**.

## Priority order

Every screen is ordered by `docs/PRD.md` "What Wearers do most": trust (where the Recording is) → what came out (Commitments first) → getting it out → checking it → finding and setup. A lower priority sits below, and looks quieter than, a higher one.

## Layout

- **One leading edge.** Text, glyphs and headers start on one line. A leading glyph sits in a fixed-width column.
- **Group by space.** `xs`–`s` inside a group, `xl` between groups; a header sits `s` above its rows. A list section is the only container.
- **One meta line.** Facts (Mode, time, duration, Series, Partial, Imported) form one `footnote` secondary line joined by ` · `, wrapping as a sentence. Glyph-and-word pairs use `TightLabelStyle`.
- **One trailing control per row.** Everything else goes in swipe actions and the context menu.
- **Accessibility sizes** stack what sat side by side and never truncate a title.

### iPhone Notes

1. Large title "Notes"; toolbar Import Audio File (opens Files), Filter menu (once there are Notes; the subtitle names a filter that is on) and Settings menu. Bottom bar: Record leading (ink glass, records in Auto; touch and hold for Memo, Meeting or Lecture), search trailing. An import shows a glass line above the bar: one leading column (a spinner, or for a file over a minute the voice ring filling as it is read) centred on "Importing" over the file name (one line, truncated in the middle so the extension shows), and Cancel, which removes everything the import made; at accessibility sizes Cancel goes under the text. A file that can't be read gets an alert and no Note. Files shared into WristNote (Voice Memos, Files) import the same way.
2. **In progress** section while any Note is not ready, newest first: state glyph and word in its tone, then Mode and time; Retry trails a failed row. While Notes wait for the Engine, its action (Add Your OpenAI Key) is the section's last row and why is its footer; with none waiting, one compact prompt.
3. Next calendar event card (Calendar on, no search): when, title, hours, then one row with Record on Watch (ink) and a compact neutral Template menu that says inside why it was chosen.
4. Day groups, newest first. Row: meta line, title (`headline`, 2 lines), one-liner (`subheadline` secondary, 2 lines), then non-zero counts: Commitments in ink, Flagged Marks secondary. Play is a swipe and context-menu action.
5. System search at the bottom.

### iPhone Note

1. Toolbar: Add to Reminders (when the Note has to-dos), Share. The title lives in the content; the toolbar shows it once it scrolls under.
2. Header: meta line; event and attendees line when present; title (`title.bold`); one-liner (`body`).
3. Not ready: a status block (state glyph and word, where the audio is, Retry when failed) in place of the Items.
4. Note | Transcript segmented control.
5. Items: Commitments, Tasks, Asks, Follow-ups, Decisions → Template sections → Flagged Marks → Key points, Terms, Review questions, Open questions. Each kind's Items share one inset-grouped section, rows split by hairlines that start at the text, as in Reminders. Item line: text (`body`), one meta line (`footnote` secondary: owner · due · Unsure · In Reminders, truncating at its end; the person glyph in front only when the line fits), Evidence trailing. A to-do (Commitment, Task, Ask): the system tick in the leading glyph column (empty circle, filled in the kind's colour when done; done text secondary), title (`body`) after Reminders' priority marks in ink ("!", "!!", "!!!" for low, medium, high; VoiceOver says the priority in words), details (`subheadline` secondary, 2 lines, a tap shows all), then the meta line with the due day and time short ("Wed, 23 Dec at 15:00").
6. **Details** group last: Written with, Made by, Delivered to, Series, Start sound.

### iPhone Recording

The Watch's Recording on a full-screen cover, same order and colours: elapsed time with the red dot, Mode and Mark count under it; red Stop inside the red level ring; Mark and Pause as glass capsules at the bottom. Paused or interrupted: time and state on top, Resume in the ink ring, Stop below. After Stop: the Undo ring drains for 3 seconds. Nothing loops: the dot is steady. The first non-memo Recording shows "Tell people you're recording" as a medium sheet.

### Live Activity

Lock Screen and Dynamic Island for a Recording: state glyph (red mic only while recording), state word, Mode, and the elapsed time as a system timer text (held when paused), so it is not updated each second. An iPhone Recording adds Pause or Resume (ink) and Stop (red) as bordered buttons; a Watch Recording only shows when its audio last arrived, since the Watch keeps control. Compact: glyph and timer; minimal: the timer, the glyph when there is no time. It ends at Stop, dismissed at once (Undo starts it again), and never starts when the Wearer turned Live Activities off; recording is the same either way.

### Watch

- **Home**: record control filling the ink ring at the top; one state line under it for the latest Recording (sending, sent, the Note's state, its title when ready, failed and safe), or before the first Note where Notes appear; Recent Notes as full-width rows, the first peeking. Settings gear in the corner, gone from Start until the Recording has reached the iPhone.
- **Recording**: live dot, elapsed time and Mark count on top; large red Stop inside the level ring; Mark and Pause in the system bottom toolbar.
- **Paused / Interrupted**: the Recording's frame: state and time on one line; Resume in the ink ring; Stop leading in the bottom toolbar.
- **After Stop**: "Stopped" on top, the 3-second Undo ring, the seconds left where the state line then appears.
- **Note**: vertical pages: summary (meta, title, one-liner), one page per kind in the iPhone order, Flagged, Actions. Full-size Evidence buttons. A to-do shows its tick (read-only; ticked on the iPhone).

## Colour

Tokens in `Palette.swift`, each with light, dark and increased-contrast values. Surfaces are the system grouped backgrounds.

- **Ink** (`accent`, `accentFill` under white text): the primary action, Commitments, the ring. At most these three per screen.
- **Mic red** (`live`): the microphone is on, and only that: Stop, the recording ring, the dot.
- **Attention** (orange): something needs the Wearer, with `exclamationmark.triangle`. Delete uses the system destructive role.
- **Waiting**: secondary label. The words are the Glossary's status words (Syncing, Waiting to process, Processing), each with its own circle glyph (`arrow.up.circle`, `clock`, the dotted ring).
- **Kind colours** (`ask`, `followUp`, `decision`): the kind's glyph only.
- Every state is a glyph and a word.

## Type

System text styles only (Dynamic Type, Vietnamese diacritics). Titles `title.bold` on the Note, `headline` in rows; reading text `body`; one-liner in rows `subheadline` secondary; meta `footnote` secondary; section headers `headline` in title case, like the Glossary's headings (In Progress, Details, Key Points); state words `subheadline.semibold` in their tone. Time running (elapsed, durations, Undo, Evidence time) uses `Typography.liveNumerals`. Onboarding titles `largeTitle.bold`, left-aligned.

## Shape and glass

Buttons are capsules; cards use `Radius.card` and nest with `Radius.concentric`. Glass is for controls (Watch record control, toolbars, search, the next-event Record button); content stays on solid surfaces; the only tinted glass is Stop while recording.

## Motion and haptics

Tokens in `Motion.swift` and `Haptic.swift`; `MotionPolicy` maps Reduce Motion to cross-fades and a static ring. Motion is short (under 0.5 s) and interruptible; the iPhone has nothing that loops. The voice level comes from real microphone samples. Always On: whole minutes, a resting ring, content behind `.hiddenInAlwaysOn()`. Watch haptics follow `WKHapticType`'s documented meanings (`RecordingHaptic`).

## The voice ring

One circle tells the Recording's story: ink at rest around Record → red, swelling with the level, around Stop → draining over Undo → filling as Chunks reach the iPhone → closing into a checkmark → the dotted ring glyph beside "Processing". The app icon (`Apps/Icon/AppIcon.icon`) is the same ring around a speech mark.

## Notifications

Built by `NoteNotificationContent` (DestinationKit), posted by the iPhone and mirrored to the Watch; every one is active, never Time Sensitive (docs/research/apple-hig.md).

- **Note ready**: title = the Note's title; subtitle = Mode at time ("Memo at 3:49 PM", the day too when not today); body leads with the open Commitments ("2 Commitments: Send Lan the deck by Thu, Book the room"), else the one-liner. Tapping opens the Note, so there is no Open button; the deliver button (Add to Reminders) comes first, so Double Tap presses it.
- **Waiting or not written**: once per Note, never repeated, removed when the Note is ready. Says why and "Your Recording is safe on your iPhone."; offers Retry, or Add Key when the key is missing or refused.
- **Couldn't Add to Reminders**: only when no screen showed it (automatic delivery, or the notification's button), with Try Again. A success is not announced; the Note's Items show "In Reminders".
- **Show Note Text in Notifications** (Privacy settings, on by default): off, the title is generic too ("Note Ready"), since the Watch's short look shows it. Every category sets a hidden-previews placeholder.
- Errors met inside the app show in context, not as notifications.

## Components

- **Status**: glyph and word in its `Tone`, no fill.
- **Evidence** (`EvidenceButton`): play glyph and the time in live numerals; secondary text with a 44 pt tap area on the iPhone, a full-size button on the Watch. Never ink.
- **Errors** (`ProblemLabel`): attention orange with the warning glyph.
- **Empty state**: `ContentUnavailableView`, the ink ring around `applewatch`, one sentence naming the next step.
- **Sheets**: system sheet, large (bold, left-aligned) title, the system close button; a scrolling form confirms with the toolbar's confirmation action, a page that does not scroll as a form (onboarding) has one prominent capsule in a bottom `safeAreaBar`; settings apply as they change.
- **Add to Reminders**: a scrolling form sheet, so it confirms with the toolbar's confirmation action ("Add n"). The to-dos not yet in Reminders by kind, each a tick (the Template's kinds chosen) and a row opening its editor (title, details, due date and time, priority); those already in Reminders listed secondary below.
- **Templates**: system lists and forms; "write this Note again" is an ink offer; on the Watch, the Template name is one `caption2` line under the ring, shown only when it is not Default.
