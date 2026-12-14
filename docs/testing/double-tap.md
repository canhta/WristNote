# Double Tap, haptics and status states: how to check them

Double Tap needs an Apple Watch Series 9, Ultra 2 or SE 3 or newer. Everything below it also works by touch alone (the first part), which is what the simulator can show.

## How it is built

- The Wearer picks Double Tap per context in the iPhone app (Notes, hand icon): while recording (Mark, Stop, Pause / Resume, Off), on a Note notification (Open Note, Add to Reminders, Off), in a Note (Next Page, Off). `NoteKit.DoubleTapSettings` holds the choice, `TransferKit.WatchOutbox` sends it by `transferUserInfo` (at launch, when the session can reach a Watch app, and after each change), the Watch applies the last one it received.
- Recording: `RecordingDoubleTap.control(during:)` names the one control Double Tap presses on each screen, and `RecordView` enables `handGestureShortcut(.primaryAction)` on that one button only. Double Tap and a tap run the same button action, so Stop by Double Tap goes through `Recorder.stop()` and always opens the 3-second Undo. Stop is a target only while audio is being recorded: a paused or interrupted Recording ends at once (no Undo), so Double Tap never ends it. While the Undo is open Double Tap presses nothing.
- Where nothing is assigned during a Recording or the Undo, the home screen's scrolling by Double Tap is switched off, so a stray gesture does nothing.
- Notification: the buttons under the "Note ready" notification are ordered by the choice, because watchOS presses the first non-destructive button on Double Tap (Apple: "Adding actions to notifications on watchOS"). Off registers no buttons. Open Note runs in the foreground on the Watch, Add to Reminders in the background on the iPhone.
- Note pages: Double Tap scrolls a vertical-page TabView by itself; Off sets `scrollInputBehavior(.disabled, for: .handGestureShortcut)`.
- Haptics (`Apps/Watch/RecordingHaptic.swift`): start `.start`, stop `.stop`, Mark `.success`, interruption `.failure` (Pause `.click`). Resume and Undo use the start haptic.
- Status on the Watch: recording (timer screen), syncing ("Syncing x/y", "Sent to iPhone"), queued / processing / failed (rows under Recent, kept across relaunches, with the partial flag), ready (the Note itself, "Partial" on its summary page).

## Touch-only walkthrough (simulator, no Double Tap)

Needs the paired simulators from AGENTS.md. Install the Watch app, then launch it. For a run without a GUI, add `-silentMicrophone` (records silence, skips the notification prompt); with the GUI, grant the microphone and notification prompts.

1. Launch with `-seedFixtureNotes -scrollToRecent`. Recent shows three Notes in progress above the ready Notes: "Writing your Note" (processing), "Queued ... Partial: the Recording was cut short." and "Couldn't make this Note ... The audio is safe on your iPhone." (failed, red).
2. Tap the first ready Note ("Deck for Lan"). Swipe up (or turn the Digital Crown) through Commitments, Asks, Follow-ups, Decisions & Key Points, Summary (shows "Partial: the Recording was cut short."), Actions. Tap a line to expand it.
3. Go back, scroll to the top, tap Record. The timer and red dot show. Tap Mark (the flag): the count shows "1 Mark". Tap Pause: "Paused" with Resume and Stop. Tap Resume.
4. Tap Stop: "Stopped", Undo and a 3-second countdown. Tap Undo before it ends: the timer comes back. Stop again and wait: the home screen returns and "Syncing" then "Sent to iPhone" show (the simulator cannot run the transfer, so this stays on Syncing).
5. In iPhone Notes tap the hand icon: Double Tap settings (three pickers) open; change them and close. Nothing on the Watch needs Double Tap for any step above.

What was checked in this change: both apps build; `-seedFixtureNotes` stores the three statuses and the partial flag (`Statuses.json`, `Notes.json` in the Watch app container). The taps above were not run: the Mac's screen was locked, so the simulator could not be driven or screenshotted. A human should walk through steps 1 to 5 and report anything that needs Double Tap.

## Device steps for Double Tap (Apple Watch SE 3 paired with the iPhone 14 Pro Max, ready-for-human)

Install both apps on the devices. Enable Double Tap on the Watch (Settings > Gestures > Double Tap). Put the OpenAI key in on the iPhone so Notes are made.

A. Settings sync. iPhone: open Double Tap settings, choose "While Recording: Stop", "On a Note Notification: Add to Reminders", "In a Note: Next Page". Open WristNote on the Watch (no relaunch needed). Expected below. Report if a step shows the old choice. Then kill the Watch app, change a choice on the iPhone, reopen the Watch app: the new choice applies after the iPhone's message arrives (give it up to a minute).

B. While recording, one setting at a time. Start a Recording from the Watch app, keep the screen on, and double tap:
- Mark: a success haptic, the Mark count goes up, nothing else changes. Repeat three times.
- Stop: the Stop haptic, "Stopped" with Undo and a 3-second countdown. Double tap again during the countdown: nothing happens (it does not undo or end). Tap Undo: the Recording carries on. Stop again and let it run out: the Recording ends. Report whether Undo showed every time.
- Pause / Resume: the first Double Tap pauses ("Paused"), the second resumes.
- Off: Double Tap does nothing and the screen does not scroll.
- With Stop chosen, pause with a tap, then double tap: nothing happens (a paused Recording is never ended by Double Tap).

C. Haptics. With the screen on, then with the wrist down after starting: start (tap Record), Mark, Stop, and an interruption (phone call to the iPhone, or Siri). Expected: four feels you can tell apart. Report if two feel the same.

D. Note notification. Record a 10-second memo and put the wrist down. When the "Note ready" notification appears, double tap:
- "Open Note": the Watch app opens on that Note's pages. Report whether it opens the Note or only the app, and whether the long look shows two buttons (Open Note, Add to Reminders).
- "Add to Reminders": the iPhone adds the Note's Commitments (only once the Reminders Destination, issue #11, is merged; before that nothing is added and the iPhone logs that no Reminders Destination is set up). The Watch app does not open.
- "Off": the long look shows no buttons and Double Tap does nothing.

E. Note pages. Open a Note with several pages. "Next Page": Double Tap moves down one page each time. "Off": Double Tap does not move; touch and Digital Crown still do.

F. Status states. Record a memo with the iPhone out of range (Bluetooth and Wi-Fi off): the Watch shows "Syncing". Bring the iPhone back, with no OpenAI key set up (Reset on the key screen): the Note shows "Queued". Add a key: "Writing your Note", then the Note itself. To force "Couldn't make this Note", save a wrong key and record again. Report each state's wording and whether any state is missing.

Report back on the issue: Watch model and watchOS build, which steps passed, and for each failure what the Watch showed.
