import AVFAudio
import CaptureKit
import DesignKit
import NoteKit
import SwiftUI
import TransferKit
import os

@main
struct WristNoteWatchApp: App {
  @State private var notes: WatchNotes
  @State private var recording: RecordingSession
  @State private var sync: RecordingSync
  @State private var questions: QuestionModel
  @State private var evidencePlayer: EvidencePlayer
  @State private var preferences: DoubleTapPreferences
  @State private var templates = WatchTemplates()
  @State private var path: [WatchNote] = []
  @State private var isShowingSettings = false
  @AppStorage(WatchStyle.defaultsKey) private var style = WatchStyle.default
  private let notificationResponder: NotificationResponder
  /// The one link to the iPhone. It exists whether or not Recordings can be
  /// saved, so Notes, settings and answers arrive either way.
  private let link: WatchChunkLink

  init() {
    let requests = UserInfoOutbox(session: DefaultUserInfoSession(), key: "pendingWatchRequests")
    let notes = WatchNotes(requests: requests)
    let preferences = DoubleTapPreferences()
    let questions = QuestionModel()
    let templates = WatchTemplates()
    let chunks: ChunkStore?
    do {
      chunks = try ChunkStore.applicationSupport()
    } catch {
      chunks = nil
      Logger(category: "WristNoteWatchApp").error("Chunk store unavailable: \(error)")
    }
    // Got it on the iPhone reaches the session once it exists; Got it here
    // goes to the iPhone, so it does not ask again.
    let (etiquetteAcknowledgements, acknowledgeEtiquette) = AsyncStream.makeStream(of: Void.self)
    let link = WatchChunkLink(
      files: SessionFileTransfer(),
      chunks: chunks,
      requests: requests,
      notes: notes,
      answerClips: questions.clips,
      settingsArrived: { settings in Task { @MainActor in preferences.apply(settings) } },
      promptArrived: { prompt in RecordPromptNotification.post(prompt) },
      templateNamesArrived: { names in Task { @MainActor in templates.apply(names) } },
      etiquetteAcknowledged: { acknowledgeEtiquette.yield() },
      replyArrived: { reply in Task { @MainActor in questions.replyArrived(reply) } },
      answerClipArrived: { clip in Task { @MainActor in questions.clipArrived(clip) } }
    )
    let sync = RecordingSync(sender: link.sender)
    let alerts = WatchRecordingAlerts()
    let evidencePlayer = EvidencePlayer()
    let recording = RecordingSession(
      source: WatchRecordingFeedback.source,
      recordedOn: .watch,
      transport: link.sender,
      store: chunks,
      alerts: alerts,
      startSound: WatchRecordingFeedback.startSound,
      playback: evidencePlayer,
      battery: WatchBattery(),
      feedback: WatchRecordingFeedback(alerts: alerts, sync: sync),
      microphoneAllowed: { await AVAudioApplication.requestRecordPermission() },
      shareEtiquetteAcknowledgement: { requests.send(EtiquetteAcknowledgement().userInfo) }
    )
    Task {
      // Recovered Chunks are handed over before the session can send them.
      await recording.prepared()
      link.activate()
    }
    Task { [weak recording] in
      for await _ in etiquetteAcknowledgements { recording?.etiquetteAcknowledgedElsewhere() }
    }
    Task { [weak recording] in
      for await command in RecordingCommands.stream {
        switch command {
        case .start(let mode): await recording?.start(mode: mode)
        case .stop: await recording?.stop()
        }
      }
    }
    questions.sendQuestion = { link.sendQuestion($0) }
    notificationResponder = NotificationResponder(notes: notes)
    self.link = link
    _notes = State(initialValue: notes)
    _recording = State(initialValue: recording)
    _sync = State(initialValue: sync)
    _questions = State(initialValue: questions)
    _evidencePlayer = State(initialValue: evidencePlayer)
    _preferences = State(initialValue: preferences)
    _templates = State(initialValue: templates)
    #if DEBUG
      FixtureNotes.seedIfAsked(into: notes)
      FixtureTemplateName.installIfAsked(into: templates)
      FixtureQuestion.installIfAsked(into: questions)
      FixtureIntents.performIfAsked(recording: recording)
    #endif
  }

  /// Settings are offered only at rest: not while a Recording is open, in
  /// its Undo window, or still on its way to the iPhone.
  private var showsSettings: Bool {
    guard case .ready = recording.screen else { return false }
    return sync.latest?.isComplete ?? true
  }

  /// Shows the Note the Wearer opened from a notification, once it is here.
  private func openRequestedNote() {
    guard let noteID = notes.openRequest, let note = notes.recent.first(where: { $0.id == noteID })
    else { return }
    notes.openRequest = nil
    path = [note]
  }

  var body: some Scene {
    WindowGroup {
      NavigationStack(path: $path) {
        // One record screen in every state, so its ring never moves.
        RecordScreen()
          .toolbar {
            // The main screen is the record control and its ring; settings
            // wait in a corner, and not at all from Start until the Recording
            // has reached the iPhone.
            if showsSettings {
              ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape") { isShowingSettings = true }
              }
            }
          }
          .sheet(isPresented: $isShowingSettings) {
            WatchSettingsView()
          }
          .sheet(
            isPresented: Binding(
              get: { recording.explainsEtiquette },
              set: { if !$0 { recording.dismissEtiquette() } })
          ) {
            EtiquetteSheet(mode: recording.mode) { recording.acknowledgeEtiquette() }
          }
          .scrollInputBehavior(
            preferences.settings.recording.scrollsHome(during: recording.screen.activity)
              ? .enabled : .disabled,
            for: .handGestureShortcut
          )
          .navigationDestination(for: WatchNote.self) { note in
            if note.status == .ready {
              NoteDetailView(note: note)
            } else {
              NoteStatusView(note: note)
            }
          }
      }
      .environment(notes)
      .environment(recording)
      .environment(sync)
      .environment(questions)
      .environment(evidencePlayer)
      .environment(preferences)
      .environment(templates)
      .environment(\.watchStyle, style)
      .onChange(of: notes.openRequest, initial: true) { openRequestedNote() }
      .onChange(of: notes.recent) { openRequestedNote() }
      .onOpenURL { url in
        if let command = RecordingCommand(url: url) { RecordingCommands.submit(command) }
      }
      #if DEBUG
        .task {
          if let index = FixtureNotes.openedNoteIndex, notes.recent.indices.contains(index) {
            path = [notes.recent[index]]
          }
          // `-openSettings` opens Settings, for a screenshot of the styles.
          if ProcessInfo.processInfo.arguments.contains("-openSettings") {
            isShowingSettings = true
          }
        }
      #endif
    }
  }
}
