#if DEBUG
  import CaptureKit
  import NoteKit
  import PipelineKit
  import SwiftData
  import SwiftUI

  /// Carries out what `DebugLaunch` asks for once the Notes are on screen:
  /// makes or seeds Notes, opens a screen, then imports or records.
  struct DebugLaunchActions: ViewModifier {
    @Binding var path: [NoteRoute]
    @Binding var remedy: SetupRemedy?
    @Binding var isOnboarding: Bool
    let openSettings: (SettingsPage?) -> Void
    @State private var isShowingTemplateEditor = false
    @Environment(\.modelContext) private var modelContext
    @Environment(\.noteCommands) private var commands
    @Environment(RecordingSession.self) private var recording
    @Environment(AudioImportModel.self) private var imports

    func body(content: Content) -> some View {
      content
        .sheet(isPresented: $isShowingTemplateEditor) {
          TemplateEditorView(template: FixtureTemplates.client, isNew: false)
        }
        .task { await FixtureShortcuts.run(DebugLaunch.current.shortcuts) }
        .task { await run(DebugLaunch.current) }
    }

    private func run(_ launch: DebugLaunch) async {
      if launch.reportsFileProtection { ProtectionReport.run() }
      if launch.seedsTimeline { FixtureTimeline.seed(in: modelContext) }
      var fixtureNoteID: UUID?
      if launch.runsFixtureRecording {
        do {
          fixtureNoteID = try await FixtureRecording.run(with: commands)
        } catch {
          print("Fixture Recording failed: \(error)")
        }
        if launch.printsReminders { await RemindersReadback.printAll() }
      }
      if let opening = launch.opening { open(opening, fixtureNoteID: fixtureNoteID) }
      if let file = launch.importedFile { imports.importShared(file) }
      if let phone = launch.phoneRecording {
        await recording.start(mode: phone.mode)
        try? await Task.sleep(for: .seconds(2))
        if phone.pauses { await recording.pause() }
        if phone.stops { await recording.stop() }
      }
    }

    private func open(_ opening: DebugLaunch.Opening, fixtureNoteID: UUID?) {
      switch opening {
      case .settings(let page): openSettings(page)
      case .keySetup: remedy = .addKey
      case .onboarding: isOnboarding = true
      case .templateEditor: isShowingTemplateEditor = true
      case .fixtureNote: openNote { $0.id == fixtureNoteID }
      case .failedNote: openNote { $0.status == .failed }
      case .note(let title): openNote { $0.title == title }
      }
    }

    private func openNote(where matches: (Note) -> Bool) {
      let newestFirst = FetchDescriptor<Note>(sortBy: [
        SortDescriptor(\.recordedAt, order: .reverse)
      ])
      guard let note = try? modelContext.fetch(newestFirst).first(where: matches) else { return }
      path = [.note(note)]
    }
  }
#endif
