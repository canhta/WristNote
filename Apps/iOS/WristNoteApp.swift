import DestinationKit
import EngineKit
import NoteKit
import PipelineKit
import SwiftData
import SwiftUI
import TransferKit
import os

@main
struct WristNoteApp: App {
  private let store: Result<ModelContainer, any Error>
  private let reception: ChunkReception?
  private let notificationActions: NoteNotificationActions
  @State private var engineSetup: EngineSetupModel
  @State private var remindersSetup: RemindersSetupModel
  @State private var calendarSetup: CalendarSetupModel
  @State private var nextEvent: NextEventModel
  @State private var privacy: PrivacySettings
  @State private var profile = ProfileSettings()
  @State private var doubleTap: DoubleTapSettingsModel
  @Environment(\.scenePhase) private var scenePhase

  init() {
    // CloudKit sync stays off until just before App Store launch (ADR-0005).
    let store = Result {
      let directory = try PhoneStorage.store()
      let container = try ModelContainer(
        for: NoteStore.schema,
        configurations: ModelConfiguration(
          url: directory.appending(path: "WristNote.store"), cloudKitDatabase: .none)
      )
      try StoragePolicy.protectContents(of: directory)
      return container
    }
    self.store = store
    let setup = OpenAISetup(keyStore: KeychainKeyStore())
    let reminderStore = EventKitReminderStore()
    let reminderSettings = RemindersSettings()
    #if DEBUG
      let calendar =
        FixtureNextEvent.setup()
        ?? CalendarSetup(
          source: EventKitCalendarSource(), settings: CalendarSettings())
    #else
      let calendar = CalendarSetup(source: EventKitCalendarSource(), settings: CalendarSettings())
    #endif
    let outbox = WatchOutbox(channel: SessionUserInfoChannel())
    let doubleTap = DoubleTapSettingsModel(outbox: outbox)
    let reception: ChunkReception?
    do {
      reception = try ChunkReception(
        modelContainer: store.get(), setup: setup,
        reminders: RemindersDestination(store: reminderStore, settings: reminderSettings),
        calendar: calendar,
        sessionReady: { Task { @MainActor in doubleTap.sendToWatch() } })
      reception?.start()
    } catch {
      reception = nil
      Logger(subsystem: "com.canhta.wristnote", category: "app").error(
        "Chunks from the Watch can't be received: \(error)")
    }
    self.reception = reception
    notificationActions = NoteNotificationActions(reception: reception)
    _doubleTap = State(initialValue: doubleTap)
    _engineSetup = State(
      initialValue: EngineSetupModel(setup: setup) {
        await reception?.engineBecameReady()
      })
    _remindersSetup = State(
      initialValue: RemindersSetupModel(
        setup: RemindersSetup(store: reminderStore, settings: reminderSettings)))
    _calendarSetup = State(initialValue: CalendarSetupModel(setup: calendar))
    _nextEvent = State(initialValue: NextEventModel(calendar: calendar, outbox: outbox))
    _privacy = State(
      initialValue: PrivacySettings {
        await reception?.enforceRetention()
      })
  }

  var body: some Scene {
    WindowGroup {
      switch store {
      case .success(let modelContainer):
        NoteListView()
          .modelContainer(modelContainer)
          .environment(engineSetup)
          .environment(remindersSetup)
          .environment(calendarSetup)
          .environment(nextEvent)
          .environment(privacy)
          .environment(profile)
          .environment(doubleTap)
          .environment(\.retryNote, RetryNote { noteID in await reception?.retry(noteID: noteID) })
          .environment(
            \.correctWord,
            CorrectWord { noteID, segmentID, heard, meant in
              await reception?.correctWord(
                noteID: noteID, segmentID: segmentID, heard: heard, meant: meant)
            })
      case .failure:
        ContentUnavailableView(
          "Notes Unavailable",
          systemImage: "exclamationmark.triangle",
          description: Text("WristNote could not open its Note store.")
        )
      }
    }
    .onChange(of: scenePhase) {
      guard scenePhase == .active else { return }
      Task { await reception?.enforceRetention() }
    }
  }
}
