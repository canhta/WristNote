#if DEBUG
  import EngineKit
  import Foundation
  import NoteKit

  /// What this launch's arguments ask for, parsed once, for simulator checks,
  /// screenshots and the UI tests:
  /// `xcrun simctl launch <device> com.canhta.wristnote -openNote "Standup"`.
  /// The one place that knows the flags; views, wiring and fixtures read the
  /// value.
  struct DebugLaunch: Sendable {
    static let current = DebugLaunch(arguments: ProcessInfo.processInfo.arguments)

    /// The screen a launch opens over the Notes.
    enum Opening: Sendable {
      case settings(SettingsPage?)
      /// The OpenAI key's page.
      case keySetup
      case onboarding
      case templateEditor
      /// The Note of `-runFixtureRecording`.
      case fixtureNote
      /// The failed Note of `-seedStatusNotes`.
      case failedNote
      case note(title: String)
    }

    /// A Recording on this iPhone at launch: `-recordOnPhone <mode>`.
    struct PhoneRecording: Sendable {
      let mode: Mode
      /// `-thenPause`, two seconds later.
      let pauses: Bool
      /// `-thenStop`, two seconds later.
      let stops: Bool
    }

    // MARK: The Notes screen

    let opening: Opening?
    /// `-searchNotes <text>`.
    let search: String
    /// `-noteFilter all|memos|meetings|lectures|series`.
    let filter: NoteFilter
    /// `-onboardingStep <1|2>`: onboarding opens on its second or third page.
    let skippedOnboardingSteps: Int
    /// `-fixtureButton`: a toolbar button that runs a fixture Recording.
    let showsFixtureButton: Bool

    // MARK: The Note opened

    /// `-showTranscript`: on its Transcript tab.
    let showsTranscript: Bool
    /// `-scrollToEnd`: scrolled to its Details.
    let scrollsToEnd: Bool
    /// `-addToReminders`: with that sheet up.
    let addsToReminders: Bool
    /// `-correctWord`: with Correct a Word up, from the Transcript.
    let correctsAWord: Bool

    // MARK: What the launch does

    /// `-runFixtureRecording`: one fixture Recording made with a fake Engine.
    let runsFixtureRecording: Bool
    /// `-tickToDo`: ticks its second to-do off once the Note is made.
    let ticksAToDo: Bool
    /// `-printReminders`: then logs every reminder WristNote can read back.
    let printsReminders: Bool
    /// `-seedTimelineNotes`: fills an empty store with Notes.
    let seedsTimeline: Bool
    /// `-seedStatusNotes`: with it, Notes that wait, are being made, failed.
    let seedsStatusNotes: Bool
    /// `-seedTemplates`: a Template of the Wearer's own, a Mode default and a
    /// Rule that picks a Template.
    let seedsTemplates: Bool
    /// `-seedOrphanRule`: a Rule for a Series that does not exist.
    let seedsOrphanRule: Bool
    /// `-recordSpokenNote <UUID>`: a synthesized spoken Recording, made into
    /// that Note by the app's own Engine.
    let spokenNoteID: UUID?
    /// `-importFile <path>`: as if shared into WristNote.
    let importedFile: URL?
    let phoneRecording: PhoneRecording?
    /// `-performShortcut <name>,<name>`.
    let shortcuts: [String]
    /// `-reportFileProtection`.
    let reportsFileProtection: Bool

    // MARK: Stand-ins

    /// `-refuseNotes`: every Note fails as if the model declined it.
    let refusesNotes: Bool
    /// `-fixtureCalendar`: the fixture Recording is during a "Design sync".
    let usesFixtureCalendar: Bool
    /// `-fixtureNextEvent`: an event starts in 25 minutes.
    let hasNextEvent: Bool
    /// `-notifyIn <seconds>`: a Note's notification comes that much later, so
    /// it arrives with the app in the background.
    let notificationDelay: TimeInterval?
    /// `-fixtureVietnamese`: the fixture Notes are in Vietnamese.
    let isVietnamese: Bool
    /// `-silentMicrophone`: records silence instead of the microphone.
    let isMicrophoneSilent: Bool
    /// `-murmur`: a soft tone in place of that silence.
    let murmurs: Bool
    /// `-noLiveTranscript`: with it, the live transcript fails after six seconds.
    let hasNoLiveTranscript: Bool
    /// `-fullStorage`: with it, the audio stops being saved after four seconds.
    let fillsStorage: Bool
    /// `-withoutOpenAIKey`, `-keychainUnreadable` or `-olderDisclosure`;
    /// nil for the Keychain.
    let keyStore: (any KeyStore)?

    /// Whether onboarding and the setup prompt stay away: the launch puts
    /// something of its own on screen.
    var suppressesPrompts: Bool {
      opening != nil || seedsTimeline || hasNextEvent || spokenNoteID != nil
        || importedFile != nil || phoneRecording != nil
    }

    init(arguments: [String]) {
      func has(_ flag: String) -> Bool { arguments.contains(flag) }
      func value(after flag: String) -> String? {
        arguments.firstIndex(of: flag).flatMap { index in
          arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
        }
      }
      let openings: [(flag: String, opening: Opening)] = [
        ("-openPrivacy", .settings(.privacy)), ("-openProfile", .settings(.profile)),
        ("-openRules", .settings(.rules)), ("-openReminders", .settings(.reminders)),
        ("-openSending", .settings(.sending)), ("-openWebhook", .settings(.webhook)),
        ("-openCalendar", .settings(.calendar)), ("-openDoubleTap", .settings(.doubleTap)),
        ("-openTemplates", .settings(.templates)), ("-openEngineSettings", .settings(nil)),
        ("-openEngineSetup", .keySetup), ("-openOnboarding", .onboarding),
        ("-openTemplateEditor", .templateEditor), ("-openFirstNote", .fixtureNote),
        ("-openFailedNote", .failedNote),
      ]
      opening =
        value(after: "-openNote").map { .note(title: $0) }
        ?? openings.first { has($0.flag) }?.opening
      search = value(after: "-searchNotes") ?? ""
      filter =
        switch value(after: "-noteFilter") {
        case "memos": .memo
        case "meetings": .meeting
        case "lectures": .lecture
        case "series": .series
        default: .all
        }
      skippedOnboardingSteps = value(after: "-onboardingStep").flatMap { Int($0) } ?? 0
      showsFixtureButton = has("-fixtureButton")
      showsTranscript = has("-showTranscript")
      scrollsToEnd = has("-scrollToEnd")
      addsToReminders = has("-addToReminders")
      correctsAWord = has("-correctWord")
      runsFixtureRecording = has("-runFixtureRecording")
      ticksAToDo = has("-tickToDo")
      printsReminders = has("-printReminders")
      seedsTimeline = has("-seedTimelineNotes")
      seedsStatusNotes = has("-seedStatusNotes")
      seedsTemplates = has("-seedTemplates")
      seedsOrphanRule = has("-seedOrphanRule")
      spokenNoteID = value(after: "-recordSpokenNote").flatMap { UUID(uuidString: $0) }
      importedFile = value(after: "-importFile").map { URL(filePath: $0) }
      phoneRecording = value(after: "-recordOnPhone").flatMap { Mode(rawValue: $0) }.map {
        PhoneRecording(mode: $0, pauses: has("-thenPause"), stops: has("-thenStop"))
      }
      shortcuts =
        value(after: "-performShortcut")?.split(separator: ",").map { String($0) } ?? []
      reportsFileProtection = has("-reportFileProtection")
      refusesNotes = has("-refuseNotes")
      usesFixtureCalendar = has("-fixtureCalendar")
      hasNextEvent = has("-fixtureNextEvent")
      notificationDelay = value(after: "-notifyIn").flatMap { TimeInterval($0) }
      isVietnamese = has("-fixtureVietnamese")
      isMicrophoneSilent = has("-silentMicrophone")
      murmurs = has("-murmur")
      hasNoLiveTranscript = has("-noLiveTranscript")
      fillsStorage = has("-fullStorage")
      keyStore =
        if has("-withoutOpenAIKey") {
          NoKeyStore()
        } else if has("-keychainUnreadable") {
          UnreadableKeyStore()
        } else if has("-olderDisclosure") {
          OlderDisclosureKeyStore()
        } else {
          nil
        }
    }
  }
#endif
