# WristNote design

The visual language of WristNote on iOS 27 and watchOS 27. Research and sources: `docs/research/apple-design-language.md` and `docs/research/apple-hig.md`. Tokens live in code, in the `DesignKit` module (`Packages/WristKit/Sources/DesignKit`). Change a value there, never inline in a view.

## Character

WristNote is a tool you trust with your words. You raise your wrist, tap once, and talk. The Watch shows that it hears you, gives you a way to take it back, and quietly gets your words to the iPhone, which writes them up as a Note in your own voice. It is private (no account, no server of ours), calm (nothing pulses for attention except the recording dot, which pulses gently because it says the microphone is on and is steady under Reduce Motion; nothing celebrates), and fast (one tap, one glance). It looks native first: Apple's controls, Apple's glass on the controls, Apple's type. It earns its own identity through **one ink colour, one red that means only "the microphone is on", and one shape, the voice ring**, which carries a Recording from the first word to the finished Note.

Surface mode: Operate. The Wearer comes to capture or to act on a Note. Familiar affordances lead, and the world shows through palette, type, density and the voice ring.

## The voice ring

One circle, on every surface, telling one story:

| Moment | Where | What the ring does | Reduce Motion |
|---|---|---|---|
| Ready | Watch home | A thin ink ring around a neutral glass button with an ink microphone: the place your voice will go. No red: the microphone is off | Same, static |
| Recording | Watch | Turns red. Its stroke swells with the **live input level** from the microphone (real samples, not decoration) | Static red ring, plus a `waveform` symbol whose variable colour steps with the level |
| Paused / interrupted | Watch | The microphone is off again: ink ring at rest around Resume | Same |
| Stopped, Undo open | Watch | The ring drains over the 3-second Undo window around the Undo button | Countdown seconds only, ring static |
| Sending | Watch | Ink ring fills with delivered Chunks / sent Chunks | Same (fill without animation) |
| Sent | Watch | Ring closes; checkmark draws on | Checkmark appears without draw |
| Making the Note | iPhone row | A small ink ring glyph in the status pill | Same |
| Note ready | iPhone + Watch | Row pill disappears; the Note's Mode tile takes its place | Same |

The app icon is the same ring around a speech mark: `Apps/Icon/AppIcon.icon`, an Icon Composer document authored as two SVG layers (the ring, whose stroke swells toward the lower right, and the speech mark), white Liquid Glass on an ink background (gradient in light, deep ink `#17133A` in dark). The system derives the tinted and clear appearances and the watchOS circle from the same file. Render it from the repo root with Icon Composer's `ictool` (the `ictool` on `PATH` is a different tool): `"/Applications/Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/ictool" Apps/Icon/AppIcon.icon --export-image --output-file out.png --platform iOS --rendition Default --width 1024 --height 1024 --scale 1`.

## Colour

`DesignKit.Palette`. Every colour is a `ShapeStyle` with light, dark, increased-contrast light and increased-contrast dark values, resolved from the environment. The Watch is always dark.

| Token | Meaning | Light | Dark | Notes |
|---|---|---|---|---|
| `accent` (Ink) | WristNote's identity: tint, the voice ring at rest, Commitments, primary buttons | `#4F3FD8` | `#9B90FF` | Increased contrast: `#3A2BB8` / `#B9B1FF` |
| `accentFill` | Ink under white text: filled buttons (Continue, Record on Watch, Got it) | #4F3FD8 | #5B4BE6 | White text on it is at least 4.5:1 in all four appearances |
| `live` (Mic red) | **Only** "the microphone is on": the Stop control, the recording ring, the recording dot | system red | system red | Never for errors, never for delete, never while the microphone is off |
| `attention` | Something needs the Wearer: failed Note, missing key | `#C2410C` | `#FF9F5A` | Always with a glyph and a word |
| `waiting` | Queued, sending, making | secondary label | secondary label | Grey + ring glyph; waiting is not a problem |
| `kind.commitment` | Commitment Items | accent | accent | `checkmark.circle` |
| `kind.ask` | Ask Items | `#0F7B8A` | `#5ED3E3` | `arrow.down.left.circle` |
| `kind.followUp` | Follow-up Items | `#8A5A00` | `#F2C14E` | `arrow.up.right.circle` |
| `kind.decision` | Decisions | `#2E7D32` | `#7BD88F` | `checkmark.seal` |
| `kind.point` | Key points | secondary label | secondary label | `smallcircle.filled.circle` |
| `wash` | Sense of place at the top of the iPhone Note list | accent 14 % → clear | accent 22 % → clear | Flat background under Reduce Transparency or Increase Contrast |

Rules:
- Red belongs to the microphone. An error is `attention` (orange) with `exclamationmark.triangle`. Delete stays the system destructive role.
- State is never colour alone: every status pill and Item kind has a glyph and a word.
- Colour lives in the content layer (tiles, glyphs, the wash) and on the one primary action. Glass stays untinted except the Stop control while recording.

## Type

`DesignKit.Typography`. System text styles only, so Dynamic Type reaches the accessibility sizes.

- **Reading text** (Note titles, summaries, Items, transcript): SF Pro / SF Compact, default design. Note titles use `.title2.bold()` on detail and `.headline` in rows. Summaries use `.body`. Items use `.body`, with meta in `.footnote` secondary.
- **Live numerals** (elapsed time, durations, the Undo countdown, Mark count): **SF Rounded**, semibold, monospaced digits (`Typography.liveNumerals(_:)`). Rounded because the Watch's own live numbers (complications, Workout) are rounded, and it separates "time running" from "text you said". Monospaced digits keep the time from jittering.
- Section headers in a Note: `.headline`, sentence case, no caps tracking.
- Onboarding titles: `.largeTitle.bold()`, left-aligned (the system's new bolder, left-aligned alert and onboarding typography).
- No custom fonts: Vietnamese diacritics and Dynamic Type come free with the system faces.

## Spacing and shape

`DesignKit.Spacing`: `xxs 2`, `xs 4`, `s 8`, `m 12`, `l 16`, `xl 24`, `xxl 32`. Groups are tight (`xs`–`s`), and separation between groups is generous (`l`–`xl`).

`DesignKit.Radius`: `tile 8` (Mode tile and Item glyph wells), `card 16` (the few cards: next event, onboarding panels). Buttons and pills are capsules. Anything nested in a card uses the concentric radius `card − padding` (`Radius.concentric(in:padding:)`).

Mode tile: a 36 pt rounded square (`tile` radius), tinted fill at 15 % with the Mode glyph in the full colour. Memo `waveform`, Meeting `person.2.fill`, Lecture `book.fill`, unknown Mode `waveform`.

## Motion

`DesignKit.Motion`. Springs, short, and always interruptible.

| Token | Animation | Use |
|---|---|---|
| `state` | `.snappy(duration: 0.3)` | A screen's state changes (ready → recording → stopped) |
| `feedback` | `.bouncy(duration: 0.35, extraBounce: 0.1)` | A Mark lands, a pill changes |
| `level` | `.linear(duration: 0.1)` | The voice ring following the input level (~10 updates a second) |
| `drain` | `.linear(duration: undo window)` | The Undo ring draining |
| `reveal` | `.smooth(duration: 0.45)` | A Note arriving in the list |

`MotionPolicy` decides animated or static from `accessibilityReduceMotion` (tested in `DesignKitTests`). Under Reduce Motion, state changes cross-fade (`.opacity`, no scale or slide), the ring stops swelling and drains in steps, symbol effects are off, and the row-to-Note zoom becomes the standard push.

Always On (Watch, `isLuminanceReduced`): elapsed time drops to whole minutes, the level ring rests at its base width, and everything that moves settles instead of stopping.

Symbol effects: `breathe` on the recording dot (off in Always On and under Reduce Motion), `bounce` on the flag when a Mark is placed, `.replace` between record and stop glyphs, `drawOn` for the Sent checkmark.

Don't animate: list scrolling, typing, settings toggles beyond the system's own, anything repeating on the iPhone, anything that delays the next tap.

## Haptics

Watch (`RecordingHaptic`, `WKHapticType` used by its documented meaning): start, Resume and Undo `.start`, stop `.stop`, Mark `.success`, pause `.click`, interruption `.retry`.
iPhone (`DesignKit.Haptic` → `SensoryFeedback`): Note ready while looking at the list `.success`, Retry tapped `.impact(weight: .light)`, a Rule saved `.success`, an error shown `.warning`. Nothing on scroll or selection beyond the system's.

## Glass

- Glass is for controls: the Watch record control, the Watch toolbar (system), the iPhone toolbar and search (system), and the floating Record on Watch button on the next-event card.
- Content is never glass: Note rows, Items, Flagged Marks, the transcript and sheets' content stay on solid grouped surfaces.
- Never glass on glass. A glyph on glass is a plain symbol, not another glass shape.
- The only tinted glass is the Stop control while recording (`.glassProminent` with `live`). Record, Resume, Undo, Mark and Pause use the system's untinted glass.

## Components

- **Note row**: a Mode tile, the title (`headline`, 2 lines; an untitled Note that is not ready is called by its Mode and time, "Memo · 08:05", never by its status), the one-liner (`subheadline` secondary, 2 lines), then a meta line: time · duration · Series. Trailing counts with glyphs (`flag.fill` Marks, `checkmark.circle` Commitments) only when non-zero. A status pill replaces the meta line's end while the Note is not ready. A swipe action and a context menu carry Retry and Play; the row is the navigation link and zooms into the Note.
- **Status pill**: capsule, `caption.bold`, glyph + word, tinted fill 15 % with the full-colour glyph. Waiting states use the ring glyph and `waiting`; failed uses `attention`.
- **Item line**: a kind glyph in its colour, the text in `body`, and a meta line (who, due date) in `footnote` secondary. Evidence is a trailing capsule button showing the time (`0:42`, rounded numerals) with `play.fill`, 44 pt tap area.
- **Chips** (filters, meta): capsules, which become rounded rectangles at accessibility sizes where their text wraps; the selected filter uses the accent's prominent style. They are hidden while there are no Notes (behaviour owned by the Notes list).
- **Errors**: `ProblemLabel`, attention orange with `exclamationmark.triangle.fill`, on both devices. Never red.
- **Evidence**: `EvidenceButton`, the ink time capsule, on both devices.
- **Complication and Controls**: the complication is the ink ring at rest around the microphone; the Controls show each Mode's glyph; the Record toggle is red only while on.
- **Empty states**: `ContentUnavailableView` with the voice ring motif (an ink ring around `applewatch`) and one sentence that names the next step on the Watch.
- **Templates**: plain system lists and forms, no new colour. A Template is a row with its name and a one-line description (`subheadline` secondary); the picker is a system `Picker` or `Menu`, in a glass capsule on the next-event card with a `footnote` line saying why that Template was chosen. A Note's "Written with" row names its Template, and "Template changed. Write this Note again" is an ink button, not attention orange: it is an offer, not a problem. Every re-write asks first and says what changes. A preview shows the title, one-liner and sections in the form, never over the Note. On the Watch, the Template's name is a `caption2` secondary line with the Mode's glyph under the ring while recording, one line between Mark and Pause (a long name, longer in Vietnamese, is cut short there rather than hidden behind a button).
- **Sheets**: system sheets; a bold left-aligned title, one prominent capsule action at the bottom.
- **Onboarding**: one page at a time; large bold left-aligned title, one sentence, the voice ring illustration in ink, a capsule prominent Continue. The Welcome page says what the ring means.
- **Watch record screen**: the button and the ring, nothing else. The ring is 88 pt; the Stop control sits inside it with a gap the swelling stroke never closes. Elapsed time on top at display size, after a red dot that pulses gently in size, never in colour, so every frame is full system red (steady under Reduce Motion and in Always On). Mark and Pause sit in the system bottom toolbar, which watchOS keeps on screen with full-size targets on 41, 44 and 45 mm. They are the system flag and pause glyphs, named for VoiceOver; there is no room for a caption under the ring on 41 mm, where the toolbar sits. Paused and Interrupted put the state and the time on one line, then Resume in the ink ring and Stop as a glass circle, so both fit on a 41 mm Watch. While sending, a spinner stands in for the ring until the iPhone acknowledges the first Chunk. The Mark count shows next to the time. Settings (the meeting start sound) sit behind a gear in the top corner and disappear while a Recording is open.

## Do and don't

- Do let the microphone's red appear only while it is on. Don't use red for errors, deletes or brand.
- Do draw the level from real samples. Don't animate a fake waveform.
- Do put glass on controls only. Don't glass a row, a card of content or a sheet's body.
- Do use the ink accent sparingly: tint, the primary action, Commitments, the ring. Don't tint every glyph.
- Do give every status a glyph and a word. Don't rely on colour or position alone.
- Do keep motion under 0.5 s and interruptible. Don't loop anything on the iPhone, and don't make the Wearer wait for an animation.
- Don't use full-screen colour on the Watch during a Recording (HIG: long-lived views). The ring carries the state.
- Don't hide content in Always On by blurring it. Use `.hiddenInAlwaysOn()` (Note content is private).
- Don't hard-code a point size for text. A glyph sized with `.system(size:)` must sit in a `ScaledMetric`.
