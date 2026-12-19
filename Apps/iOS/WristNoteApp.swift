import DesignKit
import DestinationKit
import EngineKit
import NoteKit
import PipelineKit
import SwiftData
import SwiftUI
import TransferKit
import UIKit
import os

@main
struct WristNoteApp: App {
  private let store: Result<ModelContainer, any Error>
  private let reception: ChunkReception?
  private let uploads: BackgroundUploadTransport?
  private let notificationActions: NoteNotificationActions
  @State private var onboarding = OnboardingModel()
  @State private var engineSetup: EngineSetupModel
  @State private var remindersSetup: RemindersSetupModel
  @State private var calendarSetup: CalendarSetupModel
  @State private var nextEvent: NextEventModel
  @State private var privacy: PrivacySettings
  @State private var profile = ProfileSettings()
  @State private var rulesSettings: RulesSettingsModel
  @State private var doubleTap: DoubleTapSettingsModel
  @State private var templates: TemplatesModel
  @State private var recording: PhoneRecordingModel
  @State private var imports: AudioImportModel
  @Environment(\.scenePhase) private var scenePhase

  init() {
    let store = PhoneStore.container
    self.store = store
    #if DEBUG
      FixtureTemplates.seedIfAsked()
    #endif
    let keptReplies: KeptReplies?
    do {
      keptReplies = try KeptReplies(directory: PhoneStorage.replies())
    } catch {
      keptReplies = nil
      Logger(category: "app").error("Kept Engine replies are unavailable: \(error)")
    }
    let uploads: BackgroundUploadTransport?
    do {
      uploads = try keptReplies.map { replies in
        try BackgroundUploadTransport.background(
          uploads: PhoneStorage.uploads(), replies: replies, foreground: URLSessionTransport(),
          isActive: { await MainActor.run { UIApplication.shared.applicationState == .active } })
      }
    } catch {
      uploads = nil
      Logger(category: "app").error("Background uploads are unavailable: \(error)")
    }
    self.uploads = uploads
    let setup = OpenAISetup(
      keyStore: KeychainKeyStore(), transport: uploads ?? URLSessionTransport())
    let apple: @Sendable () -> AppleCapabilities = { .current() }
    let selection = EngineSelection(openAI: setup, apple: apple)
    let reminderStore = EventKitReminderStore()
    let reminderSettings = RemindersSettings()
    let reminders = RemindersDestination(store: reminderStore, settings: reminderSettings)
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
    let nextEvent = NextEventModel(calendar: calendar, outbox: outbox)
    let templates = TemplatesModel(
      container: try? store.get(), nextEvent: nextEvent,
      outbox: WatchContextOutbox(channel: SessionApplicationContextChannel()))
    nextEvent.refreshed = { templates.publish() }
    let reception: ChunkReception?
    do {
      reception = try ChunkReception(
        modelContainer: store.get(),
        selection: selection,
        reminders: reminders,
        calendar: calendar,
        uploads: uploads,
        sessionReady: {
          Task { @MainActor in
            doubleTap.sendToWatch()
            templates.publish()
          }
        })
      reception?.start()
    } catch {
      reception = nil
      Logger(category: "app").error(
        "Chunks from the Watch can't be received: \(error)")
    }
    self.reception = reception
    #if DEBUG
      if let reception {
        SpokenRecording.runIfAsked { try await reception.receive($0) }
      }
    #endif
    notificationActions = NoteNotificationActions(reception: reception)
    let receive: @Sendable (Chunk) async throws -> Void = { [reception] chunk in
      guard let reception else { throw PhoneRecordingError.noPipeline }
      try await reception.receive(chunk)
    }
    _recording = State(initialValue: PhoneRecordingModel(receive: receive))
    _imports = State(
      initialValue: AudioImportModel(
        receive: receive, delete: { [reception] in await reception?.delete(noteID: $0) }))
    _doubleTap = State(initialValue: doubleTap)
    #if DEBUG
      FixtureTimeline.seedOrphanRule()
    #endif
    let rulesSettings = RulesSettingsModel(destinations: [reminders])
    rulesSettings.changed = { templates.publish() }
    _rulesSettings = State(initialValue: rulesSettings)
    _templates = State(initialValue: templates)
    _engineSetup = State(
      initialValue: EngineSetupModel(setup: setup, selection: selection, apple: apple) {
        await reception?.engineBecameReady()
      })
    _remindersSetup = State(
      initialValue: RemindersSetupModel(
        setup: RemindersSetup(store: reminderStore, settings: reminderSettings)))
    _calendarSetup = State(initialValue: CalendarSetupModel(setup: calendar))
    _nextEvent = State(initialValue: nextEvent)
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
          .tint(Palette.accent)
          .modelContainer(modelContainer)
          .environment(onboarding)
          .environment(engineSetup)
          .environment(remindersSetup)
          .environment(calendarSetup)
          .environment(nextEvent)
          .environment(privacy)
          .environment(profile)
          .environment(rulesSettings)
          .environment(templates)
          .environment(\.templateActions, reception?.templateActions ?? TemplateActions.unavailable)
          .environment(doubleTap)
          .environment(recording)
          .environment(imports)
          .environment(\.retryNote, RetryNote { noteID in await reception?.retry(noteID: noteID) })
          .environment(\.toDoActions, reception?.toDoActions ?? ToDoActions.unavailable)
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
    .backgroundTask(.processingTask(QueuedNoteRetry.taskIdentifier)) { [reception] in
      await reception?.retryQueuedNotesInBackground()
    }
    .backgroundTask(.urlSession(BackgroundUploadTransport.sessionIdentifier)) { [uploads] in
      await uploads?.eventsDelivered()
    }
    .onChange(of: scenePhase) {
      switch scenePhase {
      case .active:
        Task {
          await engineSetup.refresh()
          await reception?.enforceRetention()
        }
      case .background: Task { await reception?.scheduleBackgroundRetry() }
      default: break
      }
    }
  }
}

/// The pipeline could not be set up, so the Chunks of an iPhone Recording or
/// an imported file stay with the Recorder for the next launch.
enum PhoneRecordingError: Error {
  case noPipeline
}
