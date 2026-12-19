# Apple Human Interface Guidelines that apply to WristNote

Researched 2026-12-15 from Apple's Human Interface Guidelines. The HTML pages render with JavaScript, so each page was read in its JSON form (`https://developer.apple.com/tutorials/data/design/human-interface-guidelines/<slug>.json`). The links below go to the normal pages. Quotes are verbatim. **UNVERIFIED** marks anything no primary source confirmed, including text known only from a summary of a long page.

This file holds only the rules. The audit of WristNote's code against them, and what it left open, lives with the HIG audit report, not in the repo.

## Designing for watchOS

[designing-for-watchos#Best-practices](https://developer.apple.com/design/human-interface-guidelines/designing-for-watchos#Best-practices)

- "Support quick, glanceable, single-screen interactions" that need "a simple gesture or two." "Minimize the depth of hierarchy in your app's navigation."
- People glance at the Always On display "performing concise app interactions that can last for less than a minute each."
- "Pressing the Action button initiates an essential action without looking at the screen."
- Use complications to "dive straight into your app", and notifications so people can "perform important actions without opening your app".
- For WristNote: the Record button is the screen. Recording, Mark, Stop and Undo must each be one tap, and nothing on the home screen may need a drill-down.

## Designing for iOS

[designing-for-ios#Best-practices](https://developer.apple.com/design/human-interface-guidelines/designing-for-ios#Best-practices)

- Limit onscreen controls. Adapt to Dark Mode and Dynamic Type.
- "it's especially important to let people swipe to navigate back or initiate actions in a list row."
- For WristNote: the Note list's navigation bar should not carry a button per settings screen.

## Accessibility and VoiceOver

[accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility), [voiceover#Descriptions](https://developer.apple.com/design/human-interface-guidelines/voiceover#Descriptions), [voiceover#Navigation](https://developer.apple.com/design/human-interface-guidelines/voiceover#Navigation)

- Control size, default / minimum: iOS 44x44 pt / 28x28 pt; watchOS 44x44 pt / 28x28 pt. Padding: about 12 pt around bezeled elements, about 24 pt around elements without a bezel.
- Text size, default / minimum: iOS 17 pt / 11 pt; watchOS 16 pt / 12 pt. Text should enlarge "by at least 200 percent (or 140 percent in watchOS apps)."
- Contrast: 4.5:1 for text up to 17 pt, 3:1 for 18 pt and for bold text. Check both appearances, and provide a higher-contrast scheme for Increase Contrast.
- "Prefer system-defined colors." "Convey information with more than color alone." "Offer alternatives to gestures": a swipe action also needs a button or menu.
- Reduce Motion: cut "automatic and repetitive animations, including zooming, scaling, and peripheral motion."
- "Minimize use of time-boxed interface elements." (WristNote's 3-second Undo is one; Stop stays undoable on the next screen only that long.)
- VoiceOver: "Provide alternative labels for all key interface elements." "Add labels to any custom elements your app defines." "Exclude purely decorative images from VoiceOver." Group an image with its caption as one element. "Inform VoiceOver when visible content or layout changes occur." No watchOS-specific rules.

## Typography and Dynamic Type

[typography#Supporting-Dynamic-Type](https://developer.apple.com/design/human-interface-guidelines/typography#Supporting-Dynamic-Type), [typography#watchOS](https://developer.apple.com/design/human-interface-guidelines/typography#watchOS)

- "Consider using the built-in text styles." "Make sure your app's layout adapts to all font sizes." "Increase the size of meaningful interface icons as font size increases." "Keep text truncation to a minimum as font size increases."
- "In general, avoid light font weights." SF Compact is the watchOS system font.
- watchOS text style sizes per screen (Body: 16 pt on 40–42 mm, 17 pt on 44–49 mm) are from a summary of the page: **UNVERIFIED** in detail.
- For WristNote: every `Text` uses a text style; a glyph sized with `.system(size:)` does not grow with Dynamic Type.

## Color and Dark Mode

[color#Best-practices](https://developer.apple.com/design/human-interface-guidelines/color#Best-practices), [color#Inclusive-color](https://developer.apple.com/design/human-interface-guidelines/color#Inclusive-color), [dark-mode#Best-practices](https://developer.apple.com/design/human-interface-guidelines/dark-mode#Best-practices)

- "Avoid hard-coding system color values in your app." "Avoid redefining the semantic meanings of dynamic system colors." Custom colors need light, dark and increased-contrast variants.
- "Avoid relying solely on color to differentiate between objects."
- "Dark Mode isn't supported in visionOS or watchOS." The Watch is always dark.
- iOS: "Use the system-provided label colors for labels." "Avoid offering an app-specific appearance setting." Minimum contrast 4.5:1; aim for 7:1 for small custom-colored text.
- watchOS (from a summary of the page, **UNVERIFIED**): use background color to communicate, not as decoration.

## SF Symbols

[sf-symbols](https://developer.apple.com/design/human-interface-guidelines/sf-symbols)

- Four rendering modes; "Confirm that a symbol's rendering mode works well in every context." Match symbol weight to adjacent text.
- Fill variants suit tab bars and swipe actions; outline variants suit toolbars and lists.
- "Provide alternative text labels for custom symbols." WristNote uses only system symbols.

## Layout

[layout#watchOS](https://developer.apple.com/design/human-interface-guidelines/layout#watchOS), [layout#Guides-and-safe-areas](https://developer.apple.com/design/human-interface-guidelines/layout#Guides-and-safe-areas)

- watchOS: "Avoid placing more than two or three controls side by side": at most three glyph buttons or two text buttons in a row, and only on a screen that does not scroll.
- "Be prepared for text-size changes." Respect the safe area. Lay out by size class, not device.

## Buttons and touch targets

[buttons#Best-practices](https://developer.apple.com/design/human-interface-guidelines/buttons#Best-practices), [buttons#Role](https://developer.apple.com/design/human-interface-guidelines/buttons#Role), [buttons#watchOS](https://developer.apple.com/design/human-interface-guidelines/buttons#watchOS)

- "a button needs a hit region of at least 44x44 pt". "Always include a press state for a custom button."
- "Keep the number of prominent buttons to one or two per view."
- Destructive role is for data destruction and uses system red. "Don't assign the primary role to a button that performs a destructive action."
- watchOS: inline buttons are capsules. "Prefer buttons that span the width of the screen for primary actions in your app." "Use a toolbar to place buttons in the corners." Stacked text buttons share one height.

## Lists and tables

[lists-and-tables#Best-practices](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables#Best-practices), [lists-and-tables#watchOS](https://developer.apple.com/design/human-interface-guidelines/lists-and-tables#watchOS)

- "Keep item text succinct so row content is comfortable to read." Drill-in rows use a disclosure indicator.
- watchOS: "When possible, limit the number of rows." "Constrain the length of detail views if you want to support vertical page-based navigation." (WristNote's Note detail is vertical pages.)

## Navigation and search

[searching#Best-practices](https://developer.apple.com/design/human-interface-guidelines/searching#Best-practices), [navigation-and-search](https://developer.apple.com/design/human-interface-guidelines/navigation-and-search)

- "Aim to make your app's content searchable through a single location." "Clearly display the current scope of a search" with placeholder text, a scope bar or a title.
- "Take privacy into consideration before displaying search history."
- The navigation-and-search page is only an index of component pages.

## Sheets, alerts and action sheets

[sheets#Best-practices](https://developer.apple.com/design/human-interface-guidelines/sheets#Best-practices), [sheets#watchOS](https://developer.apple.com/design/human-interface-guidelines/sheets#watchOS), [alerts#Best-practices](https://developer.apple.com/design/human-interface-guidelines/alerts#Best-practices), [action-sheets](https://developer.apple.com/design/human-interface-guidelines/action-sheets)

- Sheets: Cancel dismisses without saving, Done after finishing or saving; on iOS Cancel goes leading and Done trailing. "Display only one sheet at a time from the main interface." "Support swiping to dismiss a sheet."
- watchOS sheets: "Use a sheet only when your modal task requires a custom title or custom content presentation." "Keep sheet interactions brief and occasional."
- Alerts: "Use alerts sparingly." "Avoid using an alert merely to provide information." "Avoid showing an alert when your app starts." Titles describe the situation, not "Error". Use an alert for "an uncommon destructive action that they can't undo".
- Action sheets (SwiftUI `confirmationDialog`) offer choices about an intentional action, such as Delete. watchOS: at most four buttons including Cancel.

## Onboarding

[onboarding#Best-practices](https://developer.apple.com/design/human-interface-guidelines/onboarding#Best-practices), [onboarding#Additional-requests](https://developer.apple.com/design/human-interface-guidelines/onboarding#Additional-requests)

- "design a flow that's fast, fun, and optional." "Postpone nonessential setup flows or customization steps." "Provide reasonable default settings."
- "If your app or game needs access to private data or resources before it can function, consider integrating the permission request into your onboarding flow." Otherwise ask "when people first access the specific function."

## Privacy and permission requests

[privacy#Requesting-permission](https://developer.apple.com/design/human-interface-guidelines/privacy#Requesting-permission), [privacy#Pre-alert-screens-windows-or-views](https://developer.apple.com/design/human-interface-guidelines/privacy#Pre-alert-screens-windows-or-views), [privacy#Protecting-data](https://developer.apple.com/design/human-interface-guidelines/privacy#Protecting-data)

- "Request permission only when your app clearly needs access to the data or resource." "Avoid requesting permission at launch unless the data or resource is required for your app to function."
- Purpose strings: "a brief, complete sentence that's straightforward, specific, and easy to understand. Use sentence case, avoid passive voice, and include a period at the end."
- A screen shown before the system alert: "Include only one button and make it clear that it opens the system alert." Use "Continue" or "Next", not "Allow". "Don't include additional actions", and no cancel or close.
- "Store sensitive information in a keychain."
- App Review rejects pre-permission screens that offer a way out or say "Allow" (guideline 5.1.1(iv)). That is the common reading of the guideline, not text from the HIG: **UNVERIFIED** against the current App Review Guidelines.

## Notifications

[notifications#Best-practices](https://developer.apple.com/design/human-interface-guidelines/notifications#Best-practices), [notifications#Notification-actions](https://developer.apple.com/design/human-interface-guidelines/notifications#Notification-actions), [notifications#watchOS](https://developer.apple.com/design/human-interface-guidelines/notifications#watchOS), [managing-notifications](https://developer.apple.com/design/human-interface-guidelines/managing-notifications)

- "You need to get permission before sending any notification."
- "Avoid including sensitive, personal, or confidential information in a notification." Write body text that still works with previews hidden.
- Actions: "up to four buttons." "Avoid providing an action that merely opens your app." "Prefer nondestructive actions." Short title-case titles.
- watchOS: "Avoid using a short look as the only way to communicate important information." Long looks show up to four custom actions; the system adds Dismiss. Double Tap: "the system selects the first nondestructive action as the response."
- Interruption levels: use Time Sensitive only for events "happening now or will happen within an hour". "Use an alert — not a notification — to display an error message."

## Complications and widgets

[complications#Best-practices](https://developer.apple.com/design/human-interface-guidelines/complications#Best-practices), [widgets#Best-practices](https://developer.apple.com/design/human-interface-guidelines/widgets#Best-practices), [widgets#Rendering-modes](https://developer.apple.com/design/human-interface-guidelines/widgets#Rendering-modes)

- Families on watchOS 9+: circular, corner, inline, rectangular. "Support all complication families when possible." "Define a different deep link for each complication you support."
- "Keep privacy in mind": the watch face may be seen by others.
- "Make sure images look good in tinted mode." The Watch renders accessory widgets in full-color and accented modes; vibrant is not supported.
- "Provide a set of static placeholder images." "Avoid using color as the only way to communicate important information."
- Rectangular complications may also appear in the Smart Stack (watchOS 10+). Circular and rectangular widgets appear in the Smart Stack; corner and inline only on faces.
- Widget text "at 11 points or larger"; "inline accessory widgets offer only one tap target."

## Controls and the Action button

[controls#Platform-considerations](https://developer.apple.com/design/human-interface-guidelines/controls#Platform-considerations), [action-button#Best-practices](https://developer.apple.com/design/human-interface-guidelines/action-button#Best-practices), [action-button#watchOS](https://developer.apple.com/design/human-interface-guidelines/action-button#watchOS)

- The Controls HIG page says "Not supported in watchOS". It covers iPhone, iPad and Mac. Watch Controls are documented in the developer docs and WWDC25 instead (see `watchos-controls.md`). Its iOS rules still read well on the Watch: update the control when its action completes; "If your control title or value can vary, include a placeholder."
- Action button labels: "Keep labels as short as possible, with a maximum of three words", starting with a verb.
- On Apple Watch Ultra the page lists waypoints, dives and workouts as Action button actions. Recording is not listed.
- "Prefer using subsequent button presses to support additional functionality rather than to stop or conclude a function." WristNote's toggle stops on the second press. Whether that conflicts on an Ultra is **UNVERIFIED** (no Ultra).

## Double Tap

[gestures#Double-tap](https://developer.apple.com/design/human-interface-guidelines/gestures#Double-tap) (there is no separate double-tap page; that URL returns 404)

- "you can specify a toggle or button as the primary action in your app, or in your widget or Live Activity when the system displays it in the Smart Stack."
- "Avoid setting a primary action in views with lists, scroll views, or vertical tabs." "Choose the button that people use most commonly as the primary action in a view."
- In notifications it "acts on the first nondestructive action".
- WristNote's home screen is a scroll view with a primary action while recording (by the Wearer's choice, #19). The HIG advises against that combination.

## Smart Stack and Live Activities

[widgets#watchOS](https://developer.apple.com/design/human-interface-guidelines/widgets#watchOS), [live-activities#Best-practices](https://developer.apple.com/design/human-interface-guidelines/live-activities#Best-practices)

- Smart Stack widgets on the Watch use a black background by default (from a summary, **UNVERIFIED**).
- Live Activities suit "tasks and events that have a defined beginning and end" and run on iPhone. They reach the Watch's Smart Stack from iPhone. A Recording that starts on the iPhone (#109) gets one; a Watch Recording cannot start one on the iPhone without a push server (see "Notifications, Reminders and Live Activities" below).

## Haptics

[playing-haptics#watchOS](https://developer.apple.com/design/human-interface-guidelines/playing-haptics#watchOS), [playing-haptics#Best-practices](https://developer.apple.com/design/human-interface-guidelines/playing-haptics#Best-practices)

- "Use system-provided haptic patterns according to their documented meanings." The watchOS patterns tell the person:
  - Notification: something significant happened that needs attention.
  - Up / Down: a value crossed a threshold.
  - Success: "an action completed successfully." Failure: "an action failed." Retry: "an action failed but they can retry it."
  - Start: "an activity started… that a person can explicitly start and stop. The stop haptic usually follows this haptic." Stop: "an activity stopped."
  - Click: "the sensation of a dial clicking". "Overusing the click haptic tends to diminish its utility."
- "Avoid overusing haptics." "Make haptics optional."
- "Ensure that haptic vibrations don't disrupt experiences involving device features like the camera, gyroscope, or microphone." A haptic during a Recording may be audible in it.
- The page names the patterns; that they map one-to-one to `WKHapticType` cases is from the `WKHapticType` docs, not this page.

## Digital Crown

[digital-crown#Apple-Watch](https://developer.apple.com/design/human-interface-guidelines/digital-crown#Apple-Watch)

- "Starting with watchOS 10, the Digital Crown takes on an elevated role as the primary input for navigation": scrolling lists and switching vertical pages. Back every Crown interaction with touch.
- "Apps don't respond to presses on the Digital Crown because watchOS reserves these interactions."

## Always On

[always-on#Best-practices](https://developer.apple.com/design/human-interface-guidelines/always-on#Best-practices)

- On wrist down the system dims the display and keeps showing the app "as long as it's either frontmost or running a background session." WristNote is both while recording.
- "Hide sensitive information." "Keep important content legible and dim nonessential content." "Maintain a consistent layout." "Gracefully transition motion to a resting state."
- SwiftUI reports the dimmed state through `isLuminanceReduced` ([docs](https://developer.apple.com/documentation/swiftui/environmentvalues/isluminancereduced)). `privacySensitive(_:)` redacts only when the `privacy` redaction reason applies; the docs do not say watchOS applies it in Always On, so the app hides content itself.

## Writing

[writing#Best-practices](https://developer.apple.com/design/human-interface-guidelines/writing#Best-practices)

- "Be action oriented": label buttons with verbs. Multi-step flows go "Get Started", then "Continue" or "Next", then "Done".
- "Provide clear next steps on any blank screens." Errors sit near the problem, avoid blame and say how to fix it.
- Choose title case or sentence case per element type and keep to it.

## Loading and progress

[loading#watchOS](https://developer.apple.com/design/human-interface-guidelines/loading#watchOS), [progress-indicators#Best-practices](https://developer.apple.com/design/human-interface-guidelines/progress-indicators#Best-practices)

- watchOS: "As much as possible, avoid showing a loading indicator", but for a second or two a spinner beats a blank screen.
- Prefer determinate progress when the duration is known. Describe the task ("Asking your iPhone…"), not "Loading". "When it's feasible, let people halt processing."

## Notifications, Reminders and Live Activities (researched 2026-12-19)

For #109, #111, #112 and #113. Read from the HIG JSON, the developer docs' JSON (`https://developer.apple.com/tutorials/data/documentation/<path>.json`), WWDC transcripts on developer.apple.com/videos, support.apple.com (iOS 27 / watchOS 27 guides unless noted) and, where the doc pages are empty, the EventKit headers of the iOS 27.3 SDK in Xcode. Quotes are verbatim; timestamps are the start of the transcript paragraph.

### Interruption levels

[managing-notifications#Integrating-with-Focus](https://developer.apple.com/design/human-interface-guidelines/managing-notifications#Integrating-with-Focus), [managing-notifications#Best-practices](https://developer.apple.com/design/human-interface-guidelines/managing-notifications#Best-practices), [UNNotificationInterruptionLevel](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel), [WWDC21 10091](https://developer.apple.com/videos/play/wwdc2021/10091/)

- "You need to specify a system-defined interruption level for each noncommunication notification you send."
- Passive: "Information people can view at their leisure, like a restaurant recommendation." The system "adds the notification to the notification list without lighting up the screen or playing a sound." ([passive](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/passive))
- Active: "Information people might appreciate knowing about when it arrives". "This is the default interruption level. Active notifications won't break through system notification controls." ([active](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/active))
- Time Sensitive: "Information that directly impacts the person and requires their immediate attention, like an account security issue or a package delivery." It "can break through system controls such as Notification Summary and Focus. The user can turn off the ability for time sensitive notification interruptions." ([timeSensitive](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/timesensitive))
- "Use the Time Sensitive interruption level only for notifications that are relevant in the moment… make sure the notification is about an event that's happening now or will happen within an hour. The first time a Time Sensitive notification arrives from your app, the system describes how such a notification works and gives people a way to turn it off".
- "Build trust by accurately representing the urgency of each notification."
- WWDC21: "To configure Time Sensitive notifications, enable the associated capability via Xcode for your application." [10:58] "Do not overuse their interruptive nature" [10:41]. The entitlement's doc page (`com.apple.developer.usernotifications.time-sensitive`) returns 404: its exact requirements are **UNVERIFIED**.
- Critical: "Urgent information about health and safety"; "This interruption level requires an approved entitlement." ([critical](https://developer.apple.com/documentation/usernotifications/unnotificationinterruptionlevel/critical))
- Communication notifications are built from `INSendMessageIntent` or `INStartCallIntent` with a sender or caller ([implementing-communication-notifications](https://developer.apple.com/documentation/usernotifications/implementing-communication-notifications)). A formal ban on other apps is **UNVERIFIED**; the documented scope is messages and calls.
- The Wearer allows Time Sensitive per app ("If the app supports it, turn on Time Sensitive Notifications", [change-notification-settings](https://support.apple.com/guide/iphone/change-notification-settings-iph7c3d96bab/ios)) and per Focus ([Focus](https://support.apple.com/guide/iphone/allow-or-silence-notifications-for-a-focus-iph21d43af5b/ios)). On the Watch: "Time-sensitive notifications are always delivered immediately, even if you're using a Focus that delays most notifications." ([watch settings](https://support.apple.com/guide/watch/change-notification-settings-apd9b833c9f3/watchos))
- For WristNote: Note ready is active. A Note failure is not "happening now or within an hour" for the Wearer: the audio is safe and nothing is lost by waiting, so Time Sensitive does not fit it. Confirmations are passive. No Critical, no Communication.

### Content, threads and previews

[notifications#Best-practices](https://developer.apple.com/design/human-interface-guidelines/notifications#Best-practices), [notifications#Content](https://developer.apple.com/design/human-interface-guidelines/notifications#Content), [UNNotificationContent](https://developer.apple.com/documentation/usernotifications/unnotificationcontent), [WWDC18 806](https://developer.apple.com/videos/play/wwdc2018/806/)

- "Avoid sending multiple notifications for the same thing, even if someone hasn't responded… people may turn off all notifications from your app."
- "Avoid sending a notification that tells people to perform specific tasks within your app."
- "Use an alert — not a notification — to display an error message." Alerts appear only in a running app, so this covers errors the Wearer meets in the app; a pipeline failure in the background has no alert to show (our reading, not Apple's text).
- Title: "Prefer brief titles that people can read at a glance, especially on Apple Watch… If you can only provide a generic title for a noncommunication notification — like New Document — it can be better to let the system display your app name instead. Use title-style capitalization and no ending punctuation."
- Body: "Use complete sentences, sentence case, and proper punctuation, and don't truncate your message — the system does this automatically when necessary."
- `subtitle`: "Subtitles offer additional context in cases where the title alone isn't clear. Subtitles aren't displayed in all cases." ([subtitle](https://developer.apple.com/documentation/usernotifications/unnotificationcontent/subtitle))
- Previews hidden: "the system shows only your app icon and the default title Notification… write body text that succinctly describes the notification content without revealing too many details". Developer side: `hiddenPreviewsBodyPlaceholder` ([doc](https://developer.apple.com/documentation/usernotifications/unnotificationcategory/hiddenpreviewsbodyplaceholder)); `.hiddenPreviewsShowTitle` shows the title "even if the user has disabled notification previews" ([doc](https://developer.apple.com/documentation/usernotifications/unnotificationcategoryoptions/hiddenpreviewsshowtitle)).
- "Avoid including sensitive, personal, or confidential information in a notification." App Review 4.5.4: push notifications "should not be used to send sensitive personal or confidential information" ([guidelines](https://developer.apple.com/app-store/review/guidelines/)).
- `threadIdentifier`: "assign the same thread identifier string to all notifications that you want to group together visually." ([doc](https://developer.apple.com/documentation/usernotifications/unmutablenotificationcontent/threadidentifier)). WWDC18: "it's okay to leave the default behavior of grouping all of your apps notifications together. Often that's going to be the best experience" [22:30]; "only create threads when necessary. Don't overdo it." [26:59]
- `summaryArgument` and `summaryArgumentCount` are deprecated since iOS 15: "summaryArgument is ignored".
- `relevanceScore`: "a value between 0 and 1… The highest score gets featured in the notification summary." `targetContentIdentifier`: "Use this value to determine the content to show in your app when the user taps the notification." `filterCriteria`: evaluated "to determine if it displays the notification in the current Focus" (see `SetFocusFilterIntent`).
- For WristNote: one thread per Note groups updates but does not replace them (replacement is by request identifier, below); Apple's advice is one app-wide group unless threads earn their place. Title is the Note title, not a generic "Note ready". The app's own "Show Note text in notifications" switch must produce body text that still makes sense, and the system's hidden previews need a `hiddenPreviewsBodyPlaceholder`.

### Replacing and removing a notification

[UNNotificationRequest init](https://developer.apple.com/documentation/usernotifications/unnotificationrequest/init(identifier:content:trigger:)), [removeDeliveredNotifications](https://developer.apple.com/documentation/usernotifications/unusernotificationcenter/removedeliverednotifications(withidentifiers:))

- "If the identifier matches a previously delivered notification, the system alerts the user again, replaces the old notification with the new one, and places the new notification at the top of the list."
- "If the identifier matches a pending request, the new request replaces the pending request."
- `removeDeliveredNotifications(withIdentifiers:)` "Removes your app's notifications from Notification Center that match the specified identifiers." `deliveredNotifications()` lists what is still shown.
- Whether a replacement sent at `.passive` still alerts is not documented: **UNVERIFIED**, test on a device.
- For WristNote: a "quiet" update of the Note-ready notification is not quiet by default; replacing re-alerts. Clearing a failure notification when the Note becomes ready is `removeDeliveredNotifications` with the failure's identifier.

### Actions, Watch and Double Tap

[notifications#Notification-actions](https://developer.apple.com/design/human-interface-guidelines/notifications#Notification-actions), [UNNotificationCategory](https://developer.apple.com/documentation/usernotifications/unnotificationcategory), [adding-actions-to-notifications-on-watchos](https://developer.apple.com/documentation/watchos-apps/adding-actions-to-notifications-on-watchos), [taking-advantage-of-notification-forwarding](https://developer.apple.com/documentation/watchos-apps/taking-advantage-of-notification-forwarding)

- "Avoid providing an action that merely opens your app." `.foreground`: "Do not use this option simply to bring your app to the foreground."
- "When displaying banner notifications, the system displays only the first two actions." ([actions](https://developer.apple.com/documentation/usernotifications/unnotificationcategory/actions))
- "When someone performs a Double Tap gesture while viewing a notification on Apple Watch Series 9 or Apple Watch Ultra 2, the system invokes the first nondestructive action." Whether this holds on the Watch SE 3 is **UNVERIFIED**.
- "The system always handles background actions on the device that was the notification's target… if you send a notification to the user's iPhone and the system automatically forwards it to their Apple Watch, tapping the action runs it in the background on their iPhone."
- Forwarding: "If the user's iPhone is unlocked and the screen is on, notifications go to the phone. Otherwise, if the Apple Watch is on the user's wrist and unlocked, notifications go to the watch." A notification from the watchOS app is "Apple Watch-only."
- Short look: "you can't customize this interface"; it shows the title. "Avoid including potentially sensitive information in the notification's title." ([presenting-notifications-on-apple-watch](https://developer.apple.com/documentation/watchos-apps/presenting-notifications-on-apple-watch), [notifications#Short-looks](https://developer.apple.com/design/human-interface-guidelines/notifications#Short-looks))
- For WristNote: "Open Note" as an action duplicates the tap and goes against the HIG; Add to Reminders first, so Double Tap does it. A Note title is Note content: when the privacy switch is off the title must be generic too, since the short look shows it.

### Live Activities: when one can start

[displaying-live-data-with-live-activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities), [Activity.request](https://developer.apple.com/documentation/activitykit/activity/request(attributes:content:pushtype:)), [LiveActivityIntent](https://developer.apple.com/documentation/appintents/liveactivityintent), [AudioRecordingIntent](https://developer.apple.com/documentation/appintents/audiorecordingintent), [WWDC23 10184](https://developer.apple.com/videos/play/wwdc2023/10184/), [WWDC26 223](https://developer.apple.com/videos/play/wwdc2026/223/)

- "In general, your app needs to be in the foreground to start a Live Activity. You can update or end a Live Activity from your app while it runs in the background… However, you can start a Live Activity while your app is in the background by using an app intent that conforms to LiveActivityIntent."
- `request`: "you can't do this while your app is in the background, unless you adopt App Intents and start the Live Activity using a LiveActivityIntent." Error `.visibility`: "The app tried to start the Live Activity while it was in the background." ([doc](https://developer.apple.com/documentation/activitykit/activityauthorizationerror/visibility))
- Other ways: push-to-start through APNs (iOS 17.2+, needs a server: [push](https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications)), or a start date requested earlier from the foreground ([request(…start:)](https://developer.apple.com/documentation/activitykit/activity/request(attributes:content:pushtype:style:alertconfiguration:start:))). WWDC26: "you can start one directly any time your app is running in the foreground or a Live Activity can be scheduled to start in advance at a specific time. Alternatively, you can also start it from a push notification." [7:23]
- No document names the `audio` background mode or a WatchConnectivity wake as an exception.
- WWDC23: "Your app should only request a Live Activity after discrete user action, possibly "following" an event, or explicitly beginning a task." [3:22] HIG: "People expect Live Activities to start… even automatically… However, Live Activities that appear unexpectedly can be surprising or even unwanted." ([live-activities#Starting-updating-and-ending-a-Live-Activity](https://developer.apple.com/design/human-interface-guidelines/live-activities#Starting-updating-and-ending-a-Live-Activity))
- `AudioRecordingIntent` (iOS 18+): "In iOS, iPadOS, and watchOS, When you adopt the AudioRecordingIntent protocol, you must start a Live Activity when you begin the audio recording and keep it active as long as you record audio. If you don't start a Live Activity, the audio recording stops."
- ActivityKit lists no watchOS availability; a Watch app cannot start a Live Activity. iPhone Live Activities appear on the Watch "From a paired iPhone" ([developing-a-widgetkit-strategy](https://developer.apple.com/documentation/widgetkit/developing-a-widgetkit-strategy)).
- The Wearer can turn Live Activities off per app; check `areActivitiesEnabled` ([ActivityAuthorizationInfo](https://developer.apple.com/documentation/activitykit/activityauthorizationinfo)). `NSSupportsLiveActivities` must be YES.
- For WristNote: an iPhone Recording started in the app, or from a Record intent that is an `AudioRecordingIntent`/`LiveActivityIntent`, can start its Live Activity. A Live Activity started by a Watch Chunk arriving while the iPhone app is in the background is not possible without a push server, which WristNote does not have (no backend).

### Live Activities: lifetime, updates, controls, Watch

[displaying-live-data-with-live-activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities), [live-activities](https://developer.apple.com/design/human-interface-guidelines/live-activities), [adding-interactivity-to-widgets-and-live-activities](https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities), [WWDC24 10068](https://developer.apple.com/videos/play/wwdc2024/10068/), [WWDC24 10098](https://developer.apple.com/videos/play/wwdc2024/10098/)

- "A Live Activity can be active for up to eight hours… After the eight-hour limit, the system automatically ends the Live Activity… a Live Activity remains on the Lock Screen for a maximum of 12 hours."
- "Always end a Live Activity immediately when the task or event ends, and consider setting a custom dismissal time… In most cases, 15 to 30 minutes is adequate." Default dismissal removes it "four hours after it ended"; `.immediate` or `.after(_:)` shorten it.
- "Static and dynamic data for a Live Activity… can't exceed a combined size of 4 KB."
- "Update a Live Activity only when new content is available." Elapsed time needs no updates: `Text(timerInterval:pauseTime:countsDown:showsHours:)` ([doc](https://developer.apple.com/documentation/swiftui/text/init(timerinterval:pausetime:countsdown:showshours:))).
- "Alert people only for essential updates… don't use push notifications alongside Live Activities for the same updates." WWDC25: "If you have an urgent or important update to show, provide a User Notification." ([WWDC25 278](https://developer.apple.com/videos/play/wwdc2025/278/) [22:57])
- Controls: "Only include interactive elements for essential functionality… like music playback, workouts, or apps that access the microphone to record live audio. If you offer interactivity, prefer limiting it to a single element". WWDC24: "Controls are best for live activities that need to be played, paused or resumed. For example, a workout, a timer, or a voice memo." [6:35] "we strongly recommend sticking with just one" [6:45].
- "If you adopt the LiveActivityIntent or AudioPlaybackIntent protocol, the system runs the app intent in the app's process." "On a locked device, buttons and toggles are inactive and the system doesn't perform actions unless a person authenticates and unlocks their device."
- "Avoid displaying sensitive information… on the Lock Screen or in the Always-On display."
- Watch: "in iOS 18 and watchOS 11, your iOS Live Activity will appear in the Smart Stack on Apple Watch automatically." [0:35] "local updates… synchronize to Apple Watch, and count against its update budget." [7:15] `supplementalActivityFamilies([.small])` customizes the Smart Stack view; a tap opens the Watch app with "Supports Launch for Live Activity Attribute Types". Double Tap can act on "your Widget or Live Activity in the Smart Stack" ([WWDC24 10205](https://developer.apple.com/videos/play/wwdc2024/10205/) [11:09]).
- For WristNote: an iPhone Recording's Live Activity shows the elapsed time with a timer text, offers Pause/Resume and Stop (two controls, as Apple's Timer has pause and cancel, though the HIG prefers "a single element"), ends when the Recording stops with a short dismissal, and redacts nothing because it carries no Note content. Recordings over 8 hours lose the Live Activity; under `AudioRecordingIntent` that would stop recording (the doc's wording; **UNVERIFIED** at the 8-hour limit). Its Smart Stack copy reaches the Watch too.

### Apple's own apps

- Voice Memos: "While you're recording, you can use another app as long as it doesn't play audio on your iPhone." "If the other app starts playing audio, Voice Memos stops recording." "you can see your recording in progress in the Dynamic Island" ([make-a-recording](https://support.apple.com/guide/iphone/make-a-recording-iph4d2a39a3b/ios)); "Live Activities—such as a Voice Memo recording in progress" ([Dynamic Island](https://support.apple.com/guide/iphone/view-live-activities-in-the-dynamic-island-iph28f50d10d/ios)). A Lock Screen presentation for Voice Memos is **UNVERIFIED**.
- Timer: "The timer continues even if you open another app or if iPhone goes to sleep." "You can also tap Repeat or Stop from the Lock Screen." ([set-timers](https://support.apple.com/guide/iphone/set-timers-iph8241d6b2a/ios)). The HIG: "the Timer app's minimal Live Activity presentation displays the remaining time instead of a static icon." WWDC23: "the Timer Live Activity also offers quick controls to pause or cancel the timer." ([10194](https://developer.apple.com/videos/play/wwdc2023/10194/) [2:03])
- Live Activities are turned off per app: "go to Settings, tap Apps, tap the app… then tap Live Activities." ([Lock Screen](https://support.apple.com/guide/iphone/access-features-from-the-lock-screen-iphcd5c65ccf/ios))
- Reminders' own Time Sensitive use: "An example of a Time Sensitive notification is one from Reminders about taking medication." ([WWDC21 10091](https://developer.apple.com/videos/play/wwdc2021/10091/) [10:22])
- Calendar: "Tap Default Alert Times, tap Birthdays, Events, or All-Day Events, then choose an option." ([calendar settings](https://support.apple.com/guide/iphone/change-calendar-settings-iphc37be2016/ios)). The default values are **UNVERIFIED**.
- Notification Summary and Focus: the Wearer picks "Immediate Delivery or Scheduled Summary" per app; "When you use Focus, it delays the delivery of notifications" ([change-notification-settings](https://support.apple.com/guide/iphone/change-notification-settings-iph7c3d96bab/ios)). Apple Intelligence's Prioritize Notifications puts "Priority notifications… at the top of the stack" ([summarize-notifications](https://support.apple.com/guide/iphone/summarize-notifications-reduce-interruptions-iph1fbe7d2b9/ios)).
- For WristNote: the iPhone Record screen and Live Activity follow Voice Memos and Timer: time in the minimal view, pause/resume on the Lock Screen.

### Reminders (EventKit and the Reminders app)

[EKReminder.dueDateComponents](https://developer.apple.com/documentation/eventkit/ekreminder/duedatecomponents), [EKAlarm](https://developer.apple.com/documentation/eventkit/ekalarm), [accessing-the-event-store](https://developer.apple.com/documentation/eventkit/accessing-the-event-store), [add details](https://support.apple.com/guide/iphone/add-details-iphec7a1de82/ios), [Reminders settings](https://support.apple.com/guide/iphone/change-reminders-settings-f898416824ef/ios), [support 102484](https://support.apple.com/en-us/102484)

- "Setting a date component without an hour, minute and second component will set the reminder to be an all-day reminder." "A `nil` time zone represents a floating date." "By default, the due date is set to the system time zone."
- "On iOS, Event Kit requires that a start date is set if the due date is set". The SDK header `EKReminder.h` adds the error: "you will receive an error (EKErrorNoStartDate)".
- Priority (header `EKReminder.h`, the doc page says only "The reminder's priority."): "Priorities run from 1 (highest) to 9 (lowest). A priority of 0 means no priority. Saving a reminder with any other priority will fail." `EKReminderPriority` (header `EKTypes.h`): none 0, high 1, medium 5, low 9.
- `EKAlarm(relativeOffset:)`: "Negative offset values fire before the start of the event". `EKAlarm(absoluteDate:)`: "Creates and returns an alarm with an absolute date." Whether a reminder's relative alarm counts from its due date or start date is **UNVERIFIED**. Whether a reminder saved through EventKit with a due date but no `EKAlarm` notifies is **UNVERIFIED** (test on a device).
- `url` and `notes`: "The URL for the calendar item." / "The notes associated with the calendar item." The Reminders app accepts "a note, URL, and other details"; that it shows `EKCalendarItem.url` is **UNVERIFIED**.
- Access: "Your app can't request read-only access to either events or reminders." Write-only exists for events only; reminders need `requestFullAccessToReminders` and `NSRemindersFullAccessUsageDescription`.
- Date without time in the Reminders app: "If you set a due date for a reminder but don't assign a time, the notification appears by default at 9:00 AM." (iOS 26 article). iOS 27 setting: "Today Notification: Set a time to see notifications for all-day reminders that have been assigned a date without a time."
- Early reminders: "Tap Early Reminder, then choose when you want to be reminded. For example, "5 minutes before," "2 days before"". Urgent (iOS 26.2+): "Turn on Urgent to get an alarm when the reminder is due"; "Alarms activate even when your device is silenced or a Focus is on." No EventKit API for Urgent was found: **UNVERIFIED**.
- Smart List Today: "Items scheduled for today and overdue items" ([Smart Lists](https://support.apple.com/guide/iphone/use-smart-lists-iphe882772ed/ios)).
- For WristNote: a due day only → date components without time (the Reminders app then alerts at the Wearer's Today Notification time, if EventKit reminders behave like the app's: device test); a spoken time → hour and minute plus an absolute `EKAlarm` at that time. Always set a start date with the due date. Priority only as 1, 5 or 9. Put the Note link in `url` and in `notes`, since `url` display is unverified.
