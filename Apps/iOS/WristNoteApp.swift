import DestinationKit
import EngineKit
import NoteKit
import SwiftData
import SwiftUI
import os

@main
struct WristNoteApp: App {
  private let store: Result<ModelContainer, any Error>
  private let reception: ChunkReception?
  @State private var engineSetup: EngineSetupModel
  @State private var remindersSetup: RemindersSetupModel
  @State private var privacy: PrivacySettings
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
    let reception: ChunkReception?
    do {
      reception = try ChunkReception(
        modelContainer: store.get(), setup: setup,
        reminders: RemindersDestination(store: reminderStore, settings: reminderSettings))
      reception?.start()
    } catch {
      reception = nil
      Logger(subsystem: "com.canhta.wristnote", category: "app").error(
        "Chunks from the Watch can't be received: \(error)")
    }
    self.reception = reception
    _engineSetup = State(
      initialValue: EngineSetupModel(setup: setup) {
        await reception?.engineBecameReady()
      })
    _remindersSetup = State(
      initialValue: RemindersSetupModel(
        setup: RemindersSetup(store: reminderStore, settings: reminderSettings)))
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
          .environment(privacy)
          .environment(\.retryNote, RetryNote { noteID in await reception?.retry(noteID: noteID) })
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
