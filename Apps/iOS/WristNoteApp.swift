import CaptureKit
import DesignKit
import DestinationKit
import EngineKit
import NoteKit
import PipelineKit
import SpeakerKit
import SwiftData
import SwiftUI
import TransferKit
import UIKit
import os

@main
struct WristNoteApp: App {
  private let store: Result<ModelContainer, any Error>
  private let pipeline: PhonePipeline?
  private let uploads: BackgroundUploadTransport?
  private let commands: NoteCommands
  /// Shows on screen what the pipeline saves to Notes already shown.
  private let refresher: MainContextRefresher?
  @State private var onboarding = OnboardingModel()
  @State private var engineSetup: EngineSetup
  @State private var remindersSetup: RemindersSetupModel
  @State private var webhookSetup: WebhookSetupModel
  @State private var calendarSetup: CalendarSetupModel
  @State private var nextEvent: NextEventModel
  @State private var privacy: PrivacySettings
  @State private var profile = ProfileSettings()
  @State private var rulesSettings: RulesSettingsModel
  @State private var doubleTap: DoubleTapSettingsModel
  @State private var templates: TemplatesModel
  @State private var recording: RecordingSession
  @State private var player: RecordingPlayer
  @State private var imports: AudioImportModel
  @State private var deletions: Deletions
  @Environment(\.scenePhase) private var scenePhase

  init() {
    let store = PhoneStore.container
    self.store = store
    refresher = try? MainContextRefresher(container: store.get())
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
    #if DEBUG
      let keyStore = DebugLaunch.current.keyStore ?? KeychainKeyStore()
    #else
      let keyStore = KeychainKeyStore()
    #endif
    let setup = OpenAISetup(keyStore: keyStore, transport: uploads ?? URLSessionTransport())
    let selection = EngineSelection(openAI: setup)
    let reminderStore = EventKitReminderStore()
    let reminderSettings = RemindersSettings()
    let reminders = RemindersDestination(store: reminderStore, settings: reminderSettings)
    let webhookSettings = WebhookSettings(
      keyStore: KeychainKeyStore(service: "com.canhta.wristnote.webhook"))
    // Nothing a receiver sets, such as a cookie, is kept.
    let webhookTransport = URLSessionTransport(session: URLSession(configuration: .ephemeral))
    let webhook = WebhookDestination(settings: webhookSettings, transport: webhookTransport)
    let destinations: [any Destination] = [reminders, webhook]
    #if DEBUG
      let calendar =
        FixtureNextEvent.setup()
        ?? CalendarSetup(
          source: EventKitCalendarSource(), settings: CalendarSettings())
    #else
      let calendar = CalendarSetup(source: EventKitCalendarSource(), settings: CalendarSettings())
    #endif
    let outbox = WatchOutbox.default
    let doubleTap = DoubleTapSettingsModel(outbox: outbox)
    // Got it on the Watch reaches the record screen once it exists.
    let (etiquetteFromWatch, etiquetteArrived) = AsyncStream.makeStream(of: Void.self)
    // A deleted Note takes what is left of its Recording with it.
    let (deletedNotes, noteDeleted) = AsyncStream.makeStream(of: UUID.self)
    // Whether a Watch app is reached goes to the next event's card.
    let (reachChanges, reachChanged) = AsyncStream.makeStream(of: Void.self)
    let pipeline: PhonePipeline?
    do {
      pipeline = try Self.pipeline(
        store: store.get(), selection: selection, destinations: destinations, calendar: calendar,
        uploads: uploads,
        noteDeleted: { noteDeleted.yield($0) },
        watchReachChanged: { reachesWatch in
          reachChanged.yield()
          guard reachesWatch else { return }
          Task { @MainActor in
            doubleTap.sendToWatch()
            outbox.sendEtiquetteAcknowledgement()
          }
        },
        etiquetteAcknowledgedOnWatch: {
          EtiquetteAcknowledgement.receivedFromWatch()
          etiquetteArrived.yield()
        })
    } catch {
      pipeline = nil
      Logger(category: "app").error("Chunks from the Watch can't be received: \(error)")
    }
    self.pipeline = pipeline
    let commands = pipeline?.commands ?? .unavailable
    self.commands = commands
    if let pipeline { Task { await pipeline.handle(.launched) } }
    #if DEBUG
      SpokenRecording.runIfAsked { try await commands.receive($0) }
    #endif
    let nextEvent = NextEventModel(
      calendar: calendar, outbox: outbox, templateNames: pipeline?.templateNames)
    Task { [weak nextEvent] in
      for await _ in reachChanges { nextEvent?.watchReachChanged() }
    }
    let player = RecordingPlayer()
    _player = State(initialValue: player)
    // Recordings and imported files wait for room alike.
    let (handOvers, handOver) = AsyncStream.makeStream(of: (noteID: UUID, isWaiting: Bool).self)
    let waiting: @Sendable (UUID, Bool) -> Void = { handOver.yield((noteID: $0, isWaiting: $1)) }
    let recording = PhoneRecording.session(
      receive: { try await commands.receive($0, kept: $1) }, waiting: waiting, playback: player,
      watch: outbox)
    _recording = State(initialValue: recording)
    Task { [weak recording] in
      for await _ in etiquetteFromWatch { recording?.etiquetteAcknowledgedElsewhere() }
    }
    Task { [weak recording] in
      for await (noteID, isWaiting) in handOvers {
        recording?.handOver(of: noteID, isWaiting: isWaiting)
      }
    }
    Task { [weak recording] in
      for await noteID in deletedNotes { await recording?.noteDeleted(noteID) }
    }
    // While VoiceOver or Switch Control runs, Undo waits for the Wearer's
    // next action rather than a time they may not have.
    _deletions = State(
      initialValue: Deletions(
        commands: commands,
        keepsOpen: { UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning })
    )
    _imports = State(
      initialValue: AudioImportModel(
        receive: { try await commands.receive($0, kept: $1) }, waiting: waiting,
        delete: { await commands.delete(noteID: $0) }))
    _doubleTap = State(initialValue: doubleTap)
    #if DEBUG
      FixtureTimeline.seedOrphanRule()
    #endif
    _rulesSettings = State(initialValue: RulesSettingsModel(destinations: destinations))
    _templates = State(initialValue: TemplatesModel(container: try? store.get()))
    _engineSetup = State(
      initialValue: EngineSetup(
        setup: setup, keyCheck: OpenAIKeyCheck(transport: URLSessionTransport()),
        selection: selection
      ) {
        // The app's work, not the key sheet's: the sheet closes at once.
        Task { await pipeline?.handle(.engineBecameReady) }
      })
    _remindersSetup = State(
      initialValue: RemindersSetupModel(
        setup: RemindersSetup(store: reminderStore, settings: reminderSettings)))
    _webhookSetup = State(
      initialValue: WebhookSetupModel(settings: webhookSettings, transport: webhookTransport))
    _calendarSetup = State(initialValue: CalendarSetupModel(setup: calendar))
    _nextEvent = State(initialValue: nextEvent)
    _privacy = State(
      initialValue: PrivacySettings {
        await pipeline?.handle(.retentionChanged)
      })
  }

  /// The app's one pipeline. Debug launches swap only its Engine, calendar
  /// and notifier (`FixtureSwaps`).
  @MainActor private static func pipeline(
    store: ModelContainer, selection: EngineSelection, destinations: [any Destination],
    calendar: CalendarSetup, uploads: BackgroundUploadTransport?,
    noteDeleted: @escaping @Sendable (UUID) -> Void,
    watchReachChanged: @escaping @Sendable (Bool) -> Void,
    etiquetteAcknowledgedOnWatch: @escaping @Sendable () -> Void
  ) throws -> PhonePipeline {
    #if DEBUG
      let engine: @Sendable () throws(EngineSelection.Block) -> any Engine = {
        () throws(EngineSelection.Block) in
        if let fixture = FixtureSwaps.engine() { return fixture }
        return try selection.engine()
      }
      let calendarSource: @Sendable () -> (any CalendarSource)? = {
        FixtureSwaps.calendar() ?? calendar.activeSource
      }
      let notifier: any NoteNotifier = FixtureSwaps.notifier() ?? UserNotificationNotifier()
    #else
      let engine: @Sendable () throws(EngineSelection.Block) -> any Engine = {
        () throws(EngineSelection.Block) in try selection.engine()
      }
      let calendarSource: @Sendable () -> (any CalendarSource)? = { calendar.activeSource }
      let notifier: any NoteNotifier = UserNotificationNotifier()
    #endif
    return PhonePipeline(
      modelContainer: store,
      chunkDirectory: try PhoneStorage.chunks(),
      audioDirectory: try PhoneStorage.audio(),
      engine: engine,
      speakers: DeviceSpeakerFinder(),
      destinations: destinations,
      calendar: calendarSource,
      notifier: notifier,
      noteDataRemoved: { try uploads?.remove(noteID: $0) },
      noteDeleted: noteDeleted,
      openNote: { UIApplication.shared.open($0) },
      watchReachChanged: watchReachChanged,
      etiquetteAcknowledgedOnWatch: etiquetteAcknowledgedOnWatch)
  }

  var body: some Scene {
    WindowGroup {
      switch store {
      case .success(let modelContainer):
        NoteListView()
          .tint(Color.primary)
          .modelContainer(modelContainer)
          .environment(onboarding)
          .environment(engineSetup)
          .environment(remindersSetup)
          .environment(webhookSetup)
          .environment(calendarSetup)
          .environment(nextEvent)
          .environment(privacy)
          .environment(profile)
          .environment(rulesSettings)
          .environment(templates)
          .environment(doubleTap)
          .environment(recording)
          .environment(player)
          .environment(imports)
          .environment(deletions)
          .environment(\.noteCommands, commands)
      case .failure:
        ContentUnavailableView(
          "Notes Unavailable",
          systemImage: "exclamationmark.triangle",
          description: Text("Can’t open your Notes.")
        )
      }
    }
    .backgroundTask(.processingTask(BackgroundProcessingRuns.taskIdentifier)) { [pipeline] in
      await pipeline?.handle(.backgroundRunFired)
    }
    .backgroundTask(.urlSession(BackgroundUploadTransport.sessionIdentifier)) { [uploads] in
      await uploads?.eventsDelivered()
    }
    .onChange(of: scenePhase) {
      switch scenePhase {
      case .active:
        Task {
          engineSetup.refresh()
          await pipeline?.handle(.becameActive)
        }
      case .background:
        // What waits out its Undo is deleted for good before the app
        // can be suspended.
        let task = UIApplication.shared.beginBackgroundTask()
        Task {
          await deletions.commit()
          await pipeline?.handle(.wentToBackground)
          UIApplication.shared.endBackgroundTask(task)
        }
      default: break
      }
    }
  }
}
