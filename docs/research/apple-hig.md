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
- Live Activities suit "tasks and events that have a defined beginning and end" and run on iPhone. They reach the Watch's Smart Stack from iPhone. A Recording starts on the Watch, so a Live Activity does not apply in v1.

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
