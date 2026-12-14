import NoteKit
import SwiftUI

@main
struct WristNoteWatchApp: App {
  @State private var notes: WatchNotes
  @State private var recording: RecordingModel
  @State private var questions: QuestionModel
  @State private var path: [NoteSummary] = []

  init() {
    let notes = WatchNotes()
    let questions = QuestionModel()
    let recording = RecordingModel(
      summaryArrived: { summary in
        Task { @MainActor in notes.received(summary) }
      },
      questions: questions)
    notes.requestDeletion = { [weak recording] noteID in
      recording?.requestDeletion(noteID: noteID)
    }
    notes.requestRetry = { [weak recording] noteID in
      recording?.requestRetry(noteID: noteID)
    }
    questions.sendQuestion = { [weak recording] question in
      recording?.sendQuestion(question) ?? false
    }
    _notes = State(initialValue: notes)
    _recording = State(initialValue: recording)
    _questions = State(initialValue: questions)
    #if DEBUG
      FixtureNotes.seedIfAsked(into: notes)
      FixtureQuestion.installIfAsked(into: questions)
      FixtureIntents.performIfAsked()
    #endif
  }

  var body: some Scene {
    WindowGroup {
      NavigationStack(path: $path) {
        ScrollView {
          VStack(spacing: 12) {
            RecordView()
            RecentNotesView()
          }
        }
        #if DEBUG
          .defaultScrollAnchor(FixtureNotes.scrollsToRecent ? .bottom : .top)
        #endif
        .navigationDestination(for: NoteSummary.self) { note in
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
      .onOpenURL { url in
        if let command = RecordingCommand(url: url) { RecordingCommands.submit(command) }
      }
      #if DEBUG
        .task {
          if FixtureNotes.opensFirstNote, let note = notes.recent.first { path = [note] }
        }
      #endif
    }
  }
}
