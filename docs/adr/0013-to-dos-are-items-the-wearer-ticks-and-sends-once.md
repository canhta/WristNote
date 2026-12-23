# To-dos are Items the Wearer ticks off and sends to Reminders once

Real use (#112) showed four gaps: the iPhone Note could not send to Reminders or choose what goes; Tasks and Asks never reached Reminders; nothing could be ticked off; and nothing said which Items were already reminders. An Item was also one sentence, too thin to act on.

## Decision

- **What a to-do is.** A Commitment, Task or Ask (`ItemKind.toDoKinds`). It keeps its sentence (`text`, what Eval judges) and adds a short imperative `title`, `details` (what, for whom, why, constraints, who asked, as said), a due day with a time of day when one was said (`dueHasTime`), and a `priority` set only when the speech says it is urgent. Its `quote` and Evidence time link it back to the moment in the Note. Any other kind has no title, details or priority.
- **Extraction.** `note-extraction.v5` and `apple-note-extraction.v4` ask for `toDoTitle`, `toDoDetails` and `urgent`, and the first for the due `hour` and `minute`, for both Engines, under the same strict schema. Relative days still resolve against the Recording's date (`SpokenDate`); the time is placed on that day where the Recording was made. Tuned on Eval dev only (ADR-0008); the dev cassettes and baseline were re-recorded with it. The Apple Engine's day and time are read from the quoted speech in code (`SpokenDue`): the on-device model got 2% of due days right on dev, the code 85% (#123).
- **Done.** `Item.isDone` is stored with the Note (an attribute with a default, CloudKit-compatible, ADR-0005). The iPhone Note ticks it with the system checklist idiom; the Watch Note shows it, sent as an updated `WatchNote` with no new notification.
- **Once per Destination.** A Destination that takes to-dos (`Destination.takesToDos`, Reminders) is given only the to-dos it does not have yet (`Item.deliveredTo`), whichever path asks: the automatic setting, a Rule, the Watch, the notification button, Double Tap, or Add to Reminders on the iPhone. Each Item it receives is marked, so it is never added twice and the Note shows "In Reminders".
- **Which kinds.** The automatic paths send the to-dos of the kinds the Note's Template names (`Template.toDoKinds`, snapshotted in `AppliedTemplate`); every built-in names Commitments and Tasks. Add to Reminders on the iPhone preselects the same kinds and lets the Wearer add Asks, untick any, and edit the title, details, due date and time and priority first. The edit is stored on the Item.
- **Templates.** A Template chooses only which to-do kinds are preselected and sent automatically. It never changes an Item, never reaches extraction, and never reaches the summary pass (ADR-0012).
- **Reminders** (`docs/research/apple-hig.md`, "Notifications, Reminders and Live Activities"). Title → title; details, the quote, "From the Note … at m:ss" and the link → notes, and the link → URL too, since whether Reminders shows `url` is unverified; due → due and start date components (iOS needs a start date with a due date, `EKErrorNoStartDate`): a day alone is an all-day reminder, which Reminders alerts at the Wearer's Today Notification time, and a said time adds its hour and minute and an absolute `EKAlarm` at it, so nothing alerts twice; priority → `EKReminder.priority` 1, 5 or 9.
- **Share and Copy** write each to-do as a Markdown checklist line, `- [ ] Title — due …` (`- [x]` when done), with its details indented under it.

## Why not

- **Replace `text` with the title.** Eval's judge matches Items by their sentence against gold Notes; a title would change every score without a gold title to compare with.
- **Let a Template switch Items off.** ADR-0012 holds: a Template may only change what is chosen, never what exists.
- **One Note-level delivery record.** It cannot say which Items are in Reminders, so a second path could add them again or miss the Asks the Wearer added later.
