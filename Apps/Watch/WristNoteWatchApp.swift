import DesignKit
import NoteKit
import SwiftUI

@main
struct WristNoteWatchApp: App {
  @State private var notes: WatchNotes
  @State private var recording: RecordingModel
  @State private var questions: QuestionModel
  @State private var evidencePlayer = EvidencePlayer()
  @State private var preferences: DoubleTapPreferences
  @State private var templates = WatchTemplates()
  @State private var path: [WatchNote] = []
  @State private var isShowingSettings = false
  @AppStorage(WatchStyle.defaultsKey) private var style = WatchStyle.default
  private let notificationResponder: NotificationResponder

  init() {
    let notes = WatchNotes()
    let preferences = DoubleTapPreferences()
    let questions = QuestionModel()
    let templates = WatchTemplates()
    let recording = RecordingModel(
      noteArrived: { note in Task { @MainActor in notes.received(note) } },
      settingsArrived: { settings in Task { @MainActor in preferences.apply(settings) } },
      promptArrived: { prompt in RecordPromptNotification.post(prompt) },
      deliveryArrived: { result in Task { @MainActor in notes.deliveryArrived(result) } },
      templateNamesArrived: { names in Task { @MainActor in templates.apply(names) } },
      evidence: notes.evidence,
      evidenceChanged: { _ in Task { @MainActor in notes.evidenceChanged() } },
      questions: questions
    )
    notificationResponder = NotificationResponder(notes: notes)
    notes.requestDeletion = { [weak recording] noteID in
      recording?.requestDeletion(noteID: noteID)
    }
    notes.requestRetry = { [weak recording] noteID in
      recording?.requestRetry(noteID: noteID)
    }
    notes.requestDelivery = { [weak recording] request in
      recording?.requestDelivery(noteID: request.noteID, destination: request.destination)
    }
    questions.sendQuestion = { [weak recording] question in
      recording?.sendQuestion(question) ?? false
    }
    _notes = State(initialValue: notes)
    _recording = State(initialValue: recording)
    _questions = State(initialValue: questions)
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
    return recording.sync?.isComplete ?? true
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
        Group {
          // The record screen is the ring and its controls, nothing else.
          if recording.screen == .ready {
            HomeView()
          } else {
            SessionView()
          }
        }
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
            set: { if !$0 { recording.acknowledgeEtiquette() } })
        ) {
          EtiquetteSheet { recording.acknowledgeEtiquette() }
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
        }
      #endif
    }
  }
}
