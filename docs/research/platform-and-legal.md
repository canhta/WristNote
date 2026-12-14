# Platform and legal research: watchOS recording, on-device speech, recording consent

Researched 2026-12-14 from primary sources where they could be reached. Every claim has a link. **UNVERIFIED** marks anything no primary source confirmed. Part 3 is a summary of what the sources say. It is not legal advice.

Scenario: a watchOS 26 app records a meeting of up to about 60 minutes with the wrist down and the screen off. It sends chunks to the iPhone, which uploads them to a cloud backend for transcription and AI summary.

## Part 1. watchOS

### a. Recording with the screen off: `audio` background mode, no WKExtendedRuntimeSession

- **Key name:** `audio` is a **`UIBackgroundModes`** value, not a `WKBackgroundModes` value.
  - Apple's background-modes table lists "Audio" with value `audio` for the watchOS platform, and the doc says Xcode writes the `UIBackgroundModes` array. [Configuring background execution modes](https://developer.apple.com/documentation/xcode/configuring-background-execution-modes)
  - `UIBackgroundModes` is available on watchOS 4.0+. [UIBackgroundModes](https://developer.apple.com/documentation/bundleresources/information-property-list/uibackgroundmodes)
  - Enabling Audio Background Mode "sets the UIBackgroundModes key in your extension's Info.plist". [Playing Background Audio](https://developer.apple.com/documentation/watchkit/playing-background-audio)
  - `WKBackgroundModes` holds the extended-runtime modes (`self-care`, `mindfulness`, `physical-therapy`, `alarm`) plus `workout-processing`. [WKBackgroundModes](https://developer.apple.com/documentation/bundleresources/information-property-list/wkbackgroundmodes)
- **Recording keeps running in the background (documented):** "Workout, location, background audio, and audio-recording apps appear to behave similarly to the frontmost app. However, these apps continue to run in the background throughout the entire workout, location, or audio session." Apple adds that the watch face shows a glyph that returns to the app. [Taking advantage of frontmost app state](https://developer.apple.com/documentation/watchkit/taking-advantage-of-frontmost-app-state)
- **Apple engineer confirmation and the main limit:** "Recording cannot be resumed when the app is in the background on watchOS. It must be a user-initiated event while the app is in the foreground. (Recording can then continue once the app moves to the background.)" — Apple Frameworks Engineer. [Forum 750432](https://developer.apple.com/forums/thread/750432)
  - In that thread the poster records with `.playAndRecord` and the watch face off. Recording continues until an interruption, such as a phone call or Siri, stops it.
  - After an interruption, `setActive(true)` fails while the app is in the background. The user must restart recording from the foreground.
  - The poster's follow-up asks whether long user-initiated recording is an allowed App Store use. Apple did not answer it.
- **Playback docs require a Bluetooth route, but that is for playback:** the playback guide uses `.playback` with `.longFormAudio` and says "watchOS requires a Bluetooth audio route for long-form audio". [Playing Background Audio](https://developer.apple.com/documentation/watchkit/playing-background-audio)
  - No Apple doc found states a route requirement for recording with `.record` or `.playAndRecord` from the built-in mic. **UNVERIFIED**, but forum 750432 shows built-in-mic recording working in the background.
- **No published duration limit for background recording.** No maximum length, battery cap or CPU cap was found. **UNVERIFIED.** Test 60-minute sessions on a real device.
- **Review risk:** App Review Guideline 2.5.4 says "Multitasking apps may only use background services for their intended purposes: VoIP, audio playback, location, task completion, local notifications, etc." [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
  - An Apple DTS engineer applied this rule to Audio, Workouts and Extended Runtime. [Forum 765258](https://developer.apple.com/forums/thread/765258)
  - Recording is the app's real feature, so the risk looks low. Apple has not said so in writing (see 750432 above). **UNVERIFIED.**

### b. WKExtendedRuntimeSession

- **Session types:** [Using extended runtime sessions](https://developer.apple.com/documentation/watchkit/using-extended-runtime-sessions)

  | Session type | Runs as | Time limit |
  |---|---|---|
  | Self care | Frontmost | 10 min |
  | Mindfulness | Frontmost | 1 h |
  | Physical therapy | Background | 1 h |
  | Smart alarm | Background, schedulable | 30 min |

- **Rules from the same doc:**
  - Each app can support only one session type.
  - The session must be started while the app is `.active`.
  - High sustained CPU use can cancel it (`exceededResourceLimits`).
  - "Select a session type based on the app's intended use—not based on the features that the session provides."
  - For a meditation app that plays audio throughout, Apple says to use the background audio mode instead.
- **App Review:** an Apple engineer (WWDR) said `WKExtendedRuntimeSession` "is meant to be used with self care, mindfulness, physical therapy, or smart alarm. Using the API in other use case will risk an App Review rejection." [Forum 819449](https://developer.apple.com/forums/thread/819449)
- **For this app:** none of the four types fits meeting recording, so use the `audio` background mode with an active `AVAudioSession`.

### c. Background URLSession uploads from the watch after recording stops

- [Forum 819449](https://developer.apple.com/forums/thread/819449) matches this app closely:
  - A watch app uploads about 5 MB audio chunks with a background `URLSession`.
  - Uploads keep going while recording runs. After recording stops, the 10 or more pending uploads "appear to stop and remain suspended".
  - Quinn (DTS) said "the system is free to delay background session transfer until an opportune time". On iOS this often means overnight, on Wi-Fi and mains power, and he was unsure the watch behaves the same way.
  - The thread has no resolution.
- Apple DTS has said background sessions are effectively always treated as discretionary. [Forum 751757](https://developer.apple.com/forums/thread/751757) (seen only as a search-result snippet; full thread not read)
- Another case: a phoneless watch upload worked with a **standard** (non-background) session, run during execution time from a Core Location update. [Forum 843751](https://developer.apple.com/forums/thread/843751?answerId=903533022)
- **Implication:** expect watch background uploads to stall after recording ends. The planned design, sending chunks to the iPhone, avoids this problem. You could also upload with a standard session while the audio session is still active. **UNVERIFIED** for 60-minute runs.

### d. WatchConnectivity

- **`transferFile` is not supported in the Simulator:** confirmed. "The Simulator app doesn't support the transferFile(_:metadata:) method." [transferFile](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferfile(_:metadata:))
  - **New:** the same warning applies to **`transferUserInfo`**. [transferUserInfo](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferuserinfo(_:))
  - Test both on paired devices.
- **`transferFile` behaviour:** files transfer on a background thread, are queued (`outstandingFileTransfers`), and "may throttle delivery speeds to accommodate performance and power concerns". [transferFile](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferfile(_:metadata:))
- **`sendMessage` from iPhone to Watch:** confirmed that it needs a reachable Watch app.
  - "Calling this method from your iOS app does not wake up the corresponding WatchKit extension." [sendMessage](https://developer.apple.com/documentation/watchconnectivity/wcsession/sendmessage(_:replyhandler:errorhandler:))
  - In the other direction, sending from an active watch app wakes the iOS app in the background.
  - The watch side is reachable when the extension "is running in the foreground, or is running with a high priority in the background (for example, during a workout session…)". [isReachable](https://developer.apple.com/documentation/watchconnectivity/wcsession/isreachable)
  - Whether an audio-background session counts as "high priority" is **UNVERIFIED**. One developer whose watch app recorded in audio background mode saw `isReachable == false` (no Apple reply). [Forum 762327](https://developer.apple.com/forums/thread/762327)
  - **Design for this:** use `transferFile`/`transferUserInfo` for chunks, not `sendMessage`.
- **`transferUserInfo` queuing:** dictionaries "are queued on the other device and delivered in the order in which they were sent. After a transfer begins, the transfer operation continues even if the app is suspended." [transferUserInfo](https://developer.apple.com/documentation/watchconnectivity/wcsession/transferuserinfo(_:))

### e. watchOS 26 Controls

- **Where controls appear:** "People can place your controls in the Control Center, the Smart Stack, and use them with the Action button on Apple Watch Ultra." Controls let people "perform quick actions without opening your app or to launch your app to a specific view". [WWDC25 334 What's new in watchOS 26](https://developer.apple.com/videos/play/wwdc2025/334/)
- **Where the action runs:**
  - A control from a Watch app runs its action on the Watch.
  - A control from an iPhone-only app runs on the iPhone. Controls that foreground the iPhone app don't appear on the Watch. (same session)
- **Can a control start recording?**
  - Safe route: a control that opens the Watch app, which then starts recording in the foreground. This fits the forum rule that recording must be user-initiated in the foreground ([750432](https://developer.apple.com/forums/thread/750432)).
  - Without opening the app: `AudioRecordingIntent` exists on watchOS 11+. Its doc says on watchOS "you must start a Live Activity when you begin the audio recording… If you don't start a Live Activity, the audio recording stops." [AudioRecordingIntent](https://developer.apple.com/documentation/appintents/audiorecordingintent)
  - However, ActivityKit's `Activity.request` lists no watchOS availability. [Activity.request](https://developer.apple.com/documentation/activitykit/activity/request(attributes:content:pushtype:))
  - So recording from a control without foregrounding the app is **UNVERIFIED**. Prototype it before relying on it.

### f. Voice Isolation and audio session modes

- **Which watches:**
  - Series 10 introduced a "voice isolation neural network… to suppress background noise during phone or FaceTime audio calls". [Apple Newsroom, Series 10](https://www.apple.com/newsroom/2024/09/introducing-apple-watch-series-10/)
  - Series 11 specs list "Microphone with Voice Isolation". [Series 11 tech specs](https://support.apple.com/en-us/125093)
  - No source ties it to a watchOS version or to Series 9. **UNVERIFIED.**
- **Third-party recordings:** no Apple source says Voice Isolation applies to them; the newsroom scopes it to calls.
  - The developer API for choosing mic modes, `AVCaptureDevice.MicrophoneMode` (`.voiceIsolation`), is iOS/macOS/tvOS only, **not watchOS**. [MicrophoneMode](https://developer.apple.com/documentation/avfoundation/avcapturedevice/microphonemode)
  - Treat it as **not available** to a WristNote recording. **UNVERIFIED** that the system never applies it.
- **AVAudioSession modes:**
  - `.measurement` is available on watchOS 2.0+. It minimizes "system-supplied signal processing" and uses the primary mic. [measurement](https://developer.apple.com/documentation/avfoundation/avaudiosession/mode-swift.struct/measurement)
  - The Mode list also includes `default`, `spokenAudio`, `voiceChat`, `videoRecording` and others. [AVAudioSession.Mode](https://developer.apple.com/documentation/avfaudio/avaudiosession/mode-swift.struct)
  - Per-mode watchOS availability was checked only for `.measurement`.

### g. Double Tap (`handGestureShortcut(.primaryAction)`)

- The API is available on watchOS 11.0+. It fires the control's primary action "while the control is anywhere in the frontmost scene". [handGestureShortcut](https://developer.apple.com/documentation/swiftui/view/handgestureshortcut(_:isenabled:))
- **Hardware:** Apple Watch Series 9 or later, Ultra 2 or later, or SE 3. [Apple Support 108413](https://support.apple.com/en-us/108413)
- **Limit:** Double Tap only works when the app is frontmost, so a wrist-down, backgrounded recorder won't get it. This follows from the doc's "frontmost scene" wording; it was not tested.

## Part 2. On-device speech (SpeechAnalyzer / SpeechTranscriber)

- **Platforms:** `SpeechAnalyzer` and `SpeechTranscriber` are available on iOS, iPadOS, macOS, Mac Catalyst, tvOS and visionOS 26. **Not watchOS.** [SpeechAnalyzer](https://developer.apple.com/documentation/speech/speechanalyzer), [SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber)
  - WWDC25 confirms: "available for all platforms but watchOS with certain hardware requirements". [WWDC25 277](https://developer.apple.com/videos/play/wwdc2025/277/)
  - `DictationTranscriber` is also not on watchOS. [DictationTranscriber](https://developer.apple.com/documentation/speech/dictationtranscriber)
  - Neither is `SFSpeechRecognizer`. [SFSpeechRecognizer](https://developer.apple.com/documentation/speech/sfspeechrecognizer)
- **Long-form audio:** the WWDC25 277 session says SpeechTranscriber is "good for long-form and distant audio, such as lectures, meetings, and conversations" and works "where some speakers might not be close to the mic, such as recording a meeting".
  - It runs entirely on device. Models are downloaded through `AssetInventory`, live outside the app's memory, and update automatically.
  - An app can hold only a limited number of languages at once. [WWDC25 277](https://developer.apple.com/videos/play/wwdc2025/277/)
  - Analysis takes files (`AVAudioFile`) or buffer streams. [SpeechAnalyzer](https://developer.apple.com/documentation/speech/speechanalyzer)
- **Supported languages:** Apple publishes no text list. The session transcript says "can currently transcribe these languages", but the list was only on screen.
  - Apple DTS: "We typically do not publish such lists… use the isAvailable check at runtime." [Forum 802863](https://developer.apple.com/forums/thread/802863)
  - Use `SpeechTranscriber.supportedLocales` and `supportedLocale(equivalentTo:)` at runtime. [SpeechTranscriber](https://developer.apple.com/documentation/speech/speechtranscriber)
  - **Vietnamese in SpeechTranscriber: UNVERIFIED** (no primary source found either way).
- **Vietnamese through the fallback:** `DictationTranscriber` uses the same models as on-device `SFSpeechRecognizer`. It "does not support languages… that SFSpeechRecognizer only supports via network access". [DictationTranscriber](https://developer.apple.com/documentation/speech/dictationtranscriber)
  - Apple's feature-availability page lists "Vietnamese (Vietnam)" for **on-device dictation**. [iOS feature availability](https://www.apple.com/ios/feature-availability/)
  - That suggests, but does not prove, Vietnamese support in `DictationTranscriber` and on-device `SFSpeechRecognizer`. **UNVERIFIED**; check `supportedLocales` on a device.
  - For comparison, Vietnamese is listed for Phone "Call Recording" but not for Notes "Audio Transcription" or "Call Transcription" (same page). These are consumer features, not the API.
- **English accents:** no published per-accent coverage or accuracy for `SpeechTranscriber`. Whether en-US handles accented speech is **UNVERIFIED**. Locale variants (en-GB, en-IN and others) appear in other Apple transcription feature lists (same page).
- **Accuracy:** Apple publishes no benchmark (WER) figures. WWDC claims only "faster and more flexible" than SFSpeechRecognizer and "accurate even at longer distances". [WWDC25 277](https://developer.apple.com/videos/play/wwdc2025/277/)
- **Old SFSpeechRecognizer:** some languages need the network. The doc says to "Plan for a one-minute limit on audio duration" and warns of per-device and per-app daily limits. It also advises against recognizing sensitive speech. [SFSpeechRecognizer](https://developer.apple.com/documentation/speech/sfspeechrecognizer)
- **Practical consequence:** on-device transcription can only run on the iPhone, not the Watch.

## Part 3. Legal: recording an in-person meeting on your own device

### a. Vietnam

- **Personal Data Protection Law No. 91/2025/QH15:** passed 26 Jun 2025, effective **1 Jan 2026**. [State Bank of Vietnam briefing on the Law](https://sbv.gov.vn/documents/20117/1445080/T%C3%A0i%20li%E1%BB%87u%20gi%E1%BB%9Bi%20thi%E1%BB%87u%20Lu%E1%BA%ADt%20B%E1%BA%A3o%20v%E1%BB%87%20d%E1%BB%AF%20li%E1%BB%87u%20c%C3%A1%20nh%C3%A2n.docx.docx/1334c638-924f-58e2-f754-998f8ba38e5d) (government summary, not the gazette text). From that briefing:
  - **Who it covers:** Vietnamese agencies, organisations and **individuals**. It also covers foreign entities in Vietnam, and foreign entities that process data of Vietnamese citizens.
  - **No household exemption:** the briefing mentions none. Whether the Law has a personal/household exemption is **UNVERIFIED**; the full text could not be fetched (thuvienphapluat returned 403).
  - **Consent (Art. 9):** must be voluntary and informed about the data type, the purpose, the controller, and the person's rights. It must be clear and recordable, and given per purpose. "Silence or no response" is not consent.
  - **No-consent cases:** emergencies or protecting the lawful rights of oneself or others (the processor must prove the need), security and crime, state functions, or performing an agreement with the data subject.
  - **Voice counts as biometric data** ("giọng nói").
  - **Public places and events:** audio/video recording of public activities such as conferences and seminars ("hội nghị, hội thảo") needs no consent if it does not harm honour or dignity. The recorder must still **notify** people that they are being recorded.
  - A private in-person meeting is not clearly covered by that rule.
  - Social-media and online services must not record calls without consent.
- **Decree 13/2023/ND-CP:** **replaced** by Decree 356/2025/ND-CP, effective 1 Jan 2026.
  - Source: law firms only (e.g. [LuatVietnam](https://english.luatvietnam.vn/legal-updates/new-features-of-decree-356-2025-compared-with-decree-13-2023-on-personal-data-protection-892-106712-article.html)). The official gazette text was not reached, so this is **UNVERIFIED** against it.
  - The Law's transition clause keeps consents obtained under Decree 13 valid. [SBV briefing](https://sbv.gov.vn/documents/20117/1445080/T%C3%A0i%20li%E1%BB%87u%20gi%E1%BB%9Bi%20thi%E1%BB%87u%20Lu%E1%BA%ADt%20B%E1%BA%A3o%20v%E1%BB%87%20d%E1%BB%AF%20li%E1%BB%87u%20c%C3%A1%20nh%C3%A2n.docx.docx/1334c638-924f-58e2-f754-998f8ba38e5d)
- **Civil Code 2015 (91/2015/QH13), Art. 38:** private life and personal and family secrets are inviolable. Collecting, storing, using or publishing information about a person's private life needs that person's consent unless law provides otherwise.
  - Text seen only via secondary reproductions such as [hethongphapluat.com Art. 38](https://hethongphapluat.com/bo-luat-dan-su-2015/dieu-38). The official vbpl.vn page did not render. **UNVERIFIED** against the official text.
- **Reading:** recording colleagues in a private meeting without telling them is risky under Art. 38 and the PDPL. Uploading to a cloud AI adds controller and processor duties for the app operator.

### b. United States

- **Federal law (one-party):** a person "not acting under color of law" may intercept a communication "where such person is a party to the communication or where one of the parties… has given prior consent". This does not apply if the purpose is a criminal or tortious act. [18 U.S.C. § 2511(2)(d)](https://www.law.cornell.edu/uscode/text/18/2511)
- **All-party states** per the Reporters Committee (about 11): California, Delaware, Florida, Illinois, Maryland, Massachusetts, Michigan, Montana, New Hampshire, Pennsylvania, Washington.
  - For Michigan it adds "at least for recordings made by a third party". [RCFP Reporter's Recording Guide intro](https://reporterscommittee.org/introduction-to-reporters-recording-guide/)
- **Splits (same source):**
  - Missouri and Oregon need all-party consent for **in-person** conversations.
  - Connecticut and Nevada need it for **phone calls** only.
  - Hawaii and Maine need it only in "particularly private places".
  - The RCFP Missouri entry conflicts with the common view that Missouri is one-party. **UNVERIFIED**; check the statute.
- **Caveats:** many state statutes apply only where people expect privacy (for example California's "confidential communication"). The California statute text could not be fetched (403). **UNVERIFIED.**
- **For a meeting app:** the safe default is to have every participant consent, or at least to announce the recording.

### c. EU / GDPR

- GDPR does not apply to processing "by a natural person in the course of a purely personal or household activity". [GDPR Art. 2(2)(c), EUR-Lex](https://eur-lex.europa.eu/eli/reg/2016/679/oj)
- Recital 18 says this means no connection to professional or commercial activity. It also says the Regulation **still applies to controllers or processors that provide the means** for such processing. [Recital 18](https://gdpr-info.eu/recitals/no-18/)
- **For this app:**
  - A work meeting is a professional activity, so the household exemption likely doesn't cover the user.
  - The WristNote backend is in scope as a controller or processor either way.
  - The CJEU reads the exemption narrowly (C-212/13 *Ryneš*). **UNVERIFIED**: EUR-Lex/Curia did not load.
- National criminal laws on recording private speech are separate from GDPR. They were not researched (**UNVERIFIED**).

### d. App Store Review Guidelines

- **2.5.14:** "Apps must request explicit user consent and provide a clear visual and/or audible indication when recording, logging, or otherwise making a record of user activity. This includes any use of the device camera, microphone…" [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- **5.1.2(i):** "You must clearly disclose where personal data will be shared with third parties, including with third-party AI, and obtain explicit permission before doing so." (same page)
- **5.1.1(ii):** user consent is required for data collection, with an easy way to withdraw it. (same page)
- **2.5.4:** background services only for their intended purposes. (same page)
- No guideline found that specifically addresses recording **other people** (non-users). **UNVERIFIED.** 2.5.14 and 5.1.2 are the closest.

## Open questions to test on a device

1. Does a 60-minute `.record`/`.playAndRecord` session with the built-in mic, wrist down, stay alive on Series 9/10/11 and Ultra 2? How much battery does it use?
2. Is `WCSession.isReachable` true on the watch during an audio-background recording? Do `transferFile` transfers flow during recording, or only after?
3. Do pending `transferFile` transfers continue after the recording ends and the watch app suspends?
4. Does `SpeechTranscriber.supportedLocales` include `vi_VN` on an iOS 26 iPhone? Does `DictationTranscriber`?
5. Can a watchOS control (or `AudioRecordingIntent`) start recording without opening the app?
