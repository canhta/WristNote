import NoteKit
import SwiftData
import SwiftUI

/// Every Note, newest first, with its title and status.
struct NoteListView: View {
  @Query(sort: \Note.createdAt, order: .reverse) private var notes: [Note]
  @State private var player = RecordingPlayer()
  @State private var isSettingUpEngine = false
  @State private var isChoosingReminders = false
  @State private var isChoosingCalendar = false
  @State private var isShowingPrivacy = false
  @State private var isShowingProfile = false
  @State private var isShowingRules = false
  @State private var isShowingDoubleTap = false
  @State private var path: [Note] = []
  @Environment(\.retryNote) private var retryNote
  @Environment(EngineSetupModel.self) private var engineSetup
  #if DEBUG
    @Environment(\.modelContext) private var modelContext
  #endif

  var body: some View {
    NavigationStack(path: $path) {
      List {
        if !engineSetup.isReady {
          Section {
            Button("Add Your OpenAI Key", systemImage: "key") { isSettingUpEngine = true }
          } footer: {
            Text("Recordings wait on this iPhone until an Engine can turn them into Notes.")
          }
        }
        ForEach(notes) { note in
          row(note)
        }
      }
      .navigationDestination(for: Note.self) { note in
        NoteDetailView(note: note, player: player)
      }
      .sheet(isPresented: $isSettingUpEngine) {
        EngineSetupView()
      }
      .sheet(isPresented: $isChoosingReminders) {
        RemindersSettingsView()
      }
      .sheet(isPresented: $isChoosingCalendar) {
        CalendarSettingsView()
      }
      .onOpenURL { url in
        if let noteID = NoteLink.noteID(in: url), let note = notes.first(where: { $0.id == noteID })
        {
          path = [note]
        }
      }
      .sheet(isPresented: $isShowingPrivacy) {
        PrivacySettingsView()
      }
      .sheet(isPresented: $isShowingDoubleTap) {
        DoubleTapSettingsView()
      }
      .sheet(isPresented: $isShowingProfile) {
        ProfileSettingsView()
      }
      .sheet(isPresented: $isShowingRules) {
        RulesSettingsView()
      }
      .task {
        #if DEBUG
          if FixtureRecording.opensFirstNote
            || ProcessInfo.processInfo.arguments.contains("-openPrivacy")
            || ProcessInfo.processInfo.arguments.contains("-openProfile")
          {
            return
          }
        #endif
        if !engineSetup.isReady { isSettingUpEngine = true }
      }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button("OpenAI Key", systemImage: "key") { isSettingUpEngine = true }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Profile", systemImage: "person.crop.circle") { isShowingProfile = true }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Reminders", systemImage: "checklist") { isChoosingReminders = true }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Rules", systemImage: "arrow.triangle.branch") { isShowingRules = true }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Calendar", systemImage: "calendar") { isChoosingCalendar = true }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Double Tap", systemImage: "hand.tap") { isShowingDoubleTap = true }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button("Privacy", systemImage: "hand.raised") { isShowingPrivacy = true }
        }
      }
      .safeAreaInset(edge: .bottom) {
        if let problem = player.problem {
          Text(problem)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding()
        }
      }
      .overlay {
        if notes.isEmpty && engineSetup.isReady {
          ContentUnavailableView("No Notes", systemImage: "applewatch")
        }
      }
      .navigationTitle("Notes")
      #if DEBUG
        .toolbar { FixtureRecordingButton() }
      #endif
    }
    #if DEBUG
      .task { await FixtureShortcuts.run() }
      .task {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains(ProtectionReport.launchArgument) { ProtectionReport.run() }
        if arguments.contains("-openPrivacy") { isShowingPrivacy = true }
        if arguments.contains("-openProfile") { isShowingProfile = true }
        guard arguments.contains(FixtureRecording.launchArgument) else {
          return
        }
        do {
          try await FixtureRecording.run(in: modelContext.container)
          if FixtureRecording.opensFirstNote, let note = notes.first { path = [note] }
          if ProcessInfo.processInfo.arguments.contains(RemindersReadback.launchArgument) {
            await RemindersReadback.printAll()
          }
        } catch {
          print("Fixture Recording failed: \(error)")
        }
      }
    #endif
  }
}

extension NoteListView {
  fileprivate func row(_ note: Note) -> some View {
    HStack {
      NavigationLink(value: note) {
        VStack(alignment: .leading, spacing: 4) {
          Text(note.title.isEmpty ? "Untitled Note" : note.title)
            .font(.headline)
          if !note.oneLiner.isEmpty {
            Text(note.oneLiner)
              .font(.subheadline)
              .lineLimit(2)
          }
          HStack(spacing: 6) {
            Text(note.status.label)
            if note.isPartial {
              Text("· Partial")
            }
          }
          .font(.subheadline)
          .foregroundStyle(.secondary)
        }
      }
      if note.status == .failed {
        Button("Retry", systemImage: "arrow.clockwise") {
          let noteID = note.id
          Task { await retryNote(noteID) }
        }
        .labelStyle(.iconOnly)
        .font(.title)
        .buttonStyle(.borderless)
      }
      if note.recording?.hasAudio == true {
        let isPlaying = player.playingNoteID == note.id
        Button(
          isPlaying ? "Stop" : "Play Recording",
          systemImage: isPlaying ? "stop.circle.fill" : "play.circle.fill"
        ) {
          player.toggle(note)
        }
        .labelStyle(.iconOnly)
        .font(.title)
        .buttonStyle(.borderless)
      }
    }
  }
}

extension NoteStatus {
  var label: String {
    switch self {
    case .recording: "Recording"
    case .syncing: "Syncing"
    case .queued: "Queued"
    case .processing: "Processing"
    case .ready: "Ready"
    case .failed: "Failed"
    }
  }
}
