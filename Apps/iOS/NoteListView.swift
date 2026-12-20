import CaptureKit
import DesignKit
import NoteKit
import PipelineKit
import SwiftData
import SwiftUI

/// The Notes day by day, or by Series, under what needs the Wearer first
/// (DESIGN.md, iPhone Notes): a setup problem as one row, the calendar event
/// starting within the hour, and the open to-dos that come up next.
struct NoteListView: View {
  @Query(sort: \Note.recordedAt, order: .reverse) private var notes: [Note]
  @State private var player = RecordingPlayer()
  @State private var isOnboarding = false
  @State private var isSettingUpEngine = false
  @State private var isShowingEngineSettings = false
  @State private var isChoosingReminders = false
  @State private var isChoosingCalendar = false
  @State private var isShowingPrivacy = false
  @State private var isShowingProfile = false
  @State private var isShowingRules = false
  @State private var isShowingDoubleTap = false
  #if DEBUG
    @State private var isShowingTemplates = false
    @State private var isShowingTemplateEditor = false
  #endif
  @State private var path: [NoteRoute] = []
  @State private var searchText = ""
  @State private var filter = NoteFilter.all
  @State private var actions = NoteActions()
  @State private var selection = Set<UUID>()
  @State private var editMode = EditMode.inactive
  /// The minute the next event's lead is measured from.
  @State private var now = Date.now
  @Namespace private var zoom
  @Environment(\.motionPolicy) private var motion
  @Environment(\.scenePhase) private var scenePhase
  @Environment(OnboardingModel.self) private var onboarding
  @Environment(EngineSetupModel.self) private var engineSetup
  @Environment(CalendarSetupModel.self) private var calendarSetup
  @Environment(NextEventModel.self) private var nextEvent
  @Environment(RecordingSession.self) private var recording
  @Environment(AudioImportModel.self) private var imports
  @State private var isImporting = false
  @Environment(\.noteCommands) private var commands
  #if DEBUG
    @Environment(\.modelContext) private var modelContext
  #endif

  #if DEBUG
    init() {
      let arguments = ProcessInfo.processInfo.arguments
      func value(after flag: String) -> String? {
        arguments.firstIndex(of: flag).flatMap { index in
          arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
        }
      }
      _searchText = State(initialValue: value(after: "-searchNotes") ?? "")
      _filter = State(
        initialValue: NoteFilter.allCases.first {
          $0.debugName == value(after: "-noteFilter")
        }
          ?? .all)
    }
  #endif

  /// Onboarding for a new Wearer; later, the Engine setup with its
  /// disclosure whenever Notes wait for an Engine that is not set up.
  private func showPrompt() {
    #if DEBUG
      if FixtureRecording.opensFirstNote
        || ProcessInfo.processInfo.arguments.contains(FixtureTimeline.launchArgument)
        || ProcessInfo.processInfo.arguments.contains("-openPrivacy")
        || ProcessInfo.processInfo.arguments.contains("-openProfile")
        || ProcessInfo.processInfo.arguments.contains("-openRules")
        || ProcessInfo.processInfo.arguments.contains("-openEngineSetup")
        || ProcessInfo.processInfo.arguments.contains("-openReminders")
        || ProcessInfo.processInfo.arguments.contains("-openCalendar")
        || ProcessInfo.processInfo.arguments.contains("-openDoubleTap")
        || ProcessInfo.processInfo.arguments.contains("-openOnboarding")
        || ProcessInfo.processInfo.arguments.contains("-openTemplates")
        || ProcessInfo.processInfo.arguments.contains("-openTemplateEditor")
        || ProcessInfo.processInfo.arguments.contains("-openNote")
        || ProcessInfo.processInfo.arguments.contains("-fixtureNextEvent")
        || ProcessInfo.processInfo.arguments.contains(SpokenRecording.launchArgument)
        || ProcessInfo.processInfo.arguments.contains("-recordOnPhone")
        || ProcessInfo.processInfo.arguments.contains("-importFile")
      {
        return
      }
    #endif
    switch onboarding.prompt(
      engineReady: engineSetup.isReady, hasQueuedNotes: notes.contains { $0.status == .queued })
    {
    case .onboarding: isOnboarding = true
    case .engineSetup:
      if engineSetup.block == .openAIKeyNeeded {
        isSettingUpEngine = true
      } else {
        isShowingEngineSettings = true
      }
    case nil: break
    }
  }

  private var search: NoteSearch { NoteSearch(text: searchText, mode: filter.mode) }

  var body: some View {
    // A search looks in what the Notes say, so it finds ready Notes only.
    let results = search.results(from: notes).filter { search.isEmpty || $0.status == .ready }
    NavigationStack(path: $path) {
      List(selection: $selection) {
        if search.isEmpty && engineSetup.block != nil {
          Section { engineAction }
        }
        if search.isEmpty, let event = nextEvent.event,
          event.start <= now.addingTimeInterval(NextEventRow.lead)
        {
          Section {
            NextEventRow(event: event, promptSent: nextEvent.promptSent) {
              nextEvent.recordOnWatch()
            }
            .selectionDisabled()
          }
        }
        if search.isEmpty && filter == .all {
          upNext
        }
        if filter == .series {
          seriesGroups(of: results)
        } else {
          days(of: results)
        }
        // In the list, not over it, so it never covers the rows above it.
        Section {
          emptyState(results: results)
            // A row would otherwise cut the title to one line at large sizes.
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
        }
        .listRowBackground(Color.clear)
        .selectionDisabled()
      }
      .environment(\.editMode, $editMode)
      .noteActions(actions)
      .task {
        actions.onDelete = { deleted in
          // A deleted Note's audio stops with it.
          player.stop(ifPlayingAnyOf: deleted)
          selection.subtract(deleted)
          path.removeAll { $0.note.map { deleted.contains($0.id) } ?? false }
          editMode = .inactive
        }
        while !Task.isCancelled {
          now = .now
          try? await Task.sleep(for: .seconds(60))
        }
      }
      .animation(motion.animation(.reveal), value: notes.map(\.statusName))
      .searchableOnceThereAreNotes(
        !notes.isEmpty, text: $searchText, prompt: "Search Notes and Transcripts"
      )
      // A Note deleted elsewhere, such as from the Watch, leaves the screen
      // it was open on. Compared by persistent ID, which a deleted model
      // still has.
      .onChange(of: notes.map(\.persistentModelID)) { _, ids in
        let stored = Set(ids)
        path.removeAll { $0.note.map { !stored.contains($0.persistentModelID) } ?? false }
      }
      .onChange(of: notes.isEmpty) {
        if notes.isEmpty {
          filter = .all
          searchText = ""
        }
      }
      // The last row scrolls clear of the floating search field.
      .contentMargins(.bottom, Spacing.xxl * 2, for: .scrollContent)
      .navigationDestination(for: NoteRoute.self) { route in
        switch route {
        case .note(let note):
          if motion.zoomsIntoNotes {
            NoteDetailView(note: note, player: player)
              .navigationTransition(.zoom(sourceID: note.id, in: zoom))
          } else {
            NoteDetailView(note: note, player: player)
          }
        case .series(let series):
          SeriesNotesView(series: series, search: search, player: player)
        }
      }
      .task(id: calendarSetup.isOn) { await nextEvent.refresh() }
      .onChange(of: scenePhase) {
        if scenePhase == .active {
          Task { await nextEvent.refresh() }
          showPrompt()
        }
      }
      .sheet(isPresented: $isOnboarding) {
        OnboardingView()
      }
      .sheet(isPresented: $isShowingEngineSettings) {
        EngineSettingsView()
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
        // An audio file shared into WristNote, from Voice Memos or Files.
        if url.isFileURL {
          imports.importShared(url)
        } else if let noteID = NoteLink.noteID(in: url),
          let note = notes.first(where: { $0.id == noteID })
        {
          path = [.note(note)]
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
      #if DEBUG
        .sheet(isPresented: $isShowingTemplates) {
          NavigationStack { TemplateLibraryView() }
        }
        .sheet(isPresented: $isShowingTemplateEditor) {
          TemplateEditorView(template: FixtureTemplates.client, isNew: false)
        }
      #endif
      .task { showPrompt() }
      .toolbar {
        if editMode.isEditing {
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") {
              editMode = .inactive
              selection = []
            }
          }
          ToolbarItem(placement: .bottomBar) {
            Button("Delete", role: .destructive) {
              actions.delete(notes.filter { selection.contains($0.id) }, with: commands)
            }
            .disabled(selection.isEmpty)
          }
        } else {
          if !notes.isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
              NoteFilterMenu(selection: $filter) {
                withAnimation { editMode = .active }
              }
            }
          }
          // One Settings menu instead of a button per screen (HIG, designing
          // for iOS: limit onscreen controls).
          ToolbarItem(placement: .topBarTrailing) {
            Menu("Settings", systemImage: "gearshape") {
              Button("Transcription and Writing", systemImage: "waveform") {
                isShowingEngineSettings = true
              }
              Button("Profile", systemImage: "person.crop.circle") { isShowingProfile = true }
              Button("Reminders", systemImage: "checklist") { isChoosingReminders = true }
              Button("Calendar", systemImage: "calendar") { isChoosingCalendar = true }
              Button("Rules", systemImage: "arrow.triangle.branch") { isShowingRules = true }
              Button("Double Tap", systemImage: "hand.tap") { isShowingDoubleTap = true }
              Button("Privacy", systemImage: "hand.raised") { isShowingPrivacy = true }
            }
          }
          // Record leads the bottom bar, the search field trails it.
          ToolbarItem(placement: .bottomBar) {
            RecordMenu { isImporting = true }
          }
          ToolbarSpacer(.flexible, placement: .bottomBar)
          if !notes.isEmpty {
            DefaultToolbarItem(kind: .search, placement: .bottomBar)
          }
        }
      }
      .fileImporter(
        isPresented: $isImporting, allowedContentTypes: AudioImportModel.contentTypes,
        allowsMultipleSelection: false
      ) { result in
        switch result {
        case .success(let urls): urls.forEach(imports.importPicked)
        case .failure: imports.pickerFailed()
        }
      }
      .alert(
        "Can't Import This File",
        isPresented: Binding(
          get: { imports.problem != nil }, set: { if !$0 { imports.dismissProblem() } })
      ) {
        // No actions: the system's own OK, in the interface language.
      } message: {
        if let problem = imports.problem { Text(problem) }
      }
      // The record screen stays up through the Undo window too, not only
      // while the Recording is open.
      .fullScreenCover(
        isPresented: Binding(get: { recording.screen != .ready }, set: { _ in })
      ) {
        PhoneRecordView()
      }
      .safeAreaInset(edge: .bottom) {
        if let name = imports.importing {
          ImportProgressLine(name: name, fraction: imports.fraction) { imports.cancel() }
            .padding(.horizontal, Spacing.l)
        } else if let problem = recording.problem ?? player.problem {
          ProblemLabel(problem)
            .font(.footnote)
            .padding(Spacing.l)
            .glassEffect(.regular, in: .rect(cornerRadius: Radius.card))
            .padding(.horizontal, Spacing.l)
        }
      }
      .navigationTitle("Notes")
      // The title shares the row with Filter and Settings, like Mail: the
      // first screen goes to Up Next and the Notes, not to a word.
      .toolbarTitleDisplayMode(.inlineLarge)
      .navigationSubtitle(filter == .all ? Text(verbatim: "") : Text(filter.title))
      #if DEBUG
        .toolbar {
          if FixtureRecording.showsButton { FixtureRecordingButton() }
        }
      #endif
    }
    #if DEBUG
      .task { await FixtureShortcuts.run() }
      .task {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains(ProtectionReport.launchArgument) { ProtectionReport.run() }
        if arguments.contains("-openPrivacy") { isShowingPrivacy = true }
        if arguments.contains("-openProfile") { isShowingProfile = true }
        if arguments.contains("-openRules") { isShowingRules = true }
        if arguments.contains("-openEngineSetup") { isSettingUpEngine = true }
        if arguments.contains("-openEngineSettings") { isShowingEngineSettings = true }
        if arguments.contains("-openReminders") { isChoosingReminders = true }
        if arguments.contains("-openCalendar") { isChoosingCalendar = true }
        if arguments.contains("-openDoubleTap") { isShowingDoubleTap = true }
        if arguments.contains("-openOnboarding") { isOnboarding = true }
        if arguments.contains("-openTemplates") { isShowingTemplates = true }
        if arguments.contains("-openTemplateEditor") { isShowingTemplateEditor = true }
        // `-importFile <path>` imports a file as if shared into WristNote.
        if let path = arguments.firstIndex(of: "-importFile").flatMap({
          arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil
        }) {
          imports.importShared(URL(filePath: path))
        }
        // `-recordOnPhone <mode>` (with `-silentMicrophone`) records on this
        // iPhone at launch; `-thenPause` or `-thenStop` two seconds later.
        if let mode = arguments.firstIndex(of: "-recordOnPhone").flatMap({
          arguments.indices.contains($0 + 1) ? Mode(rawValue: arguments[$0 + 1]) : nil
        }) {
          await recording.start(mode: mode)
          try? await Task.sleep(for: .seconds(2))
          if arguments.contains("-thenPause") { await recording.pause() }
          if arguments.contains("-thenStop") { await recording.stop() }
        }
        if arguments.contains(FixtureTimeline.launchArgument) {
          FixtureTimeline.seed(in: modelContext)
        }
        // With `-seedStatusNotes`, opens the failed Note, for a screenshot of
        // its status block.
        if arguments.contains("-openFailedNote"),
          let note = try? modelContext.fetch(FetchDescriptor<Note>()).first(where: {
            $0.status == .failed
          })
        {
          path = [.note(note)]
        }
        if let title = arguments.firstIndex(of: "-openNote").flatMap({
          arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil
        }),
          let note = try? modelContext.fetch(FetchDescriptor<Note>()).first(where: {
            $0.title == title
          })
        {
          path = [.note(note)]
        }
        guard arguments.contains(FixtureRecording.launchArgument) else {
          return
        }
        do {
          try await FixtureRecording.run(with: commands)
          if FixtureRecording.opensFirstNote, let note = notes.first { path = [.note(note)] }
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

/// Where the Notes screen goes: a Note, or the Notes of a Series. One type,
/// so the stack's path can hold both and drop a Note that was deleted.
enum NoteRoute: Hashable {
  case note(Note)
  case series(Series)

  var note: Note? {
    if case .note(let note) = self { note } else { nil }
  }
}

extension View {
  /// The search field, from the first Note on: before that the empty state
  /// has the screen.
  @ViewBuilder fileprivate func searchableOnceThereAreNotes(
    _ isShown: Bool, text: Binding<String>, prompt: LocalizedStringKey
  ) -> some View {
    if isShown {
      searchable(text: text, prompt: prompt)
    } else {
      self
    }
  }
}

extension NoteListView {
  /// What unblocks the Engine, as one row: the OpenAI key, or the
  /// Transcription and Writing settings with what can't run.
  @ViewBuilder fileprivate var engineAction: some View {
    switch engineSetup.block {
    case .openAIKeyNeeded:
      Button("Add Your OpenAI Key", systemImage: "key.fill") { isSettingUpEngine = true }
        .selectionDisabled()
    case .appleIntelligenceUnavailable:
      setupProblem("Can't Write Notes")
    case .onDeviceTranscriptionUnavailable:
      setupProblem("Can't Transcribe")
    case nil:
      EmptyView()
    }
  }

  private func setupProblem(_ title: LocalizedStringKey) -> some View {
    Button {
      isShowingEngineSettings = true
    } label: {
      Label(title, systemImage: "exclamationmark.triangle.fill")
        .foregroundStyle(Palette.attention)
    }
    .selectionDisabled()
  }

  /// The open to-dos that come up next, across Notes: each ticks off in place
  /// and opens its Note.
  @ViewBuilder fileprivate var upNext: some View {
    let toDos = ToDoOrder.upNext(in: notes)
    if !toDos.isEmpty {
      Section("Up Next") {
        ForEach(toDos) { item in
          if let note = item.note {
            ToDoRow(item: item, note: note, player: player, showsNote: true)
              .selectionDisabled()
          }
        }
      }
    }
  }

  /// What the list says when it shows no Notes: how to make the first one,
  /// that a filter or search found none, or how Series come about.
  @ViewBuilder fileprivate func emptyState(results: [Note]) -> some View {
    if notes.isEmpty {
      ContentUnavailableView {
        Label {
          Text("No Notes Yet")
        } icon: {
          ZStack {
            VoiceRing(.level(0), tint: Palette.accent, presentation: .resting)
              .frame(width: VoiceRing.emptyStateDiameter, height: VoiceRing.emptyStateDiameter)
            Image(systemName: "applewatch")
              .foregroundStyle(Palette.accent)
          }
        }
      } description: {
        Text("Tap Record here or on your Apple Watch.")
      }
    } else if results.isEmpty {
      if search.isEmpty {
        ContentUnavailableView {
          Label {
            Text(filter.emptyTitle)
          } icon: {
            Image(systemName: "tray")
          }
        } description: {
          Text("Nothing here yet.")
        }
      } else {
        ContentUnavailableView.search(text: searchText)
      }
    } else if filter == .series && NoteTimeline.series(of: results).isEmpty {
      ContentUnavailableView(
        "No Series Yet", systemImage: "rectangle.stack",
        description: Text("Notes from a repeating calendar event group here."))
    }
  }

  @ViewBuilder fileprivate func days(of results: [Note]) -> some View {
    ForEach(NoteTimeline.days(of: results)) { day in
      Section(Self.title(of: day.start)) {
        ForEach(day.notes) { note in
          NoteRow(note: note, player: player, actions: actions, zoom: zoom)
            .tag(note.id)
        }
      }
    }
  }

  @ViewBuilder fileprivate func seriesGroups(of results: [Note]) -> some View {
    Section {
      ForEach(NoteTimeline.series(of: results)) { group in
        NavigationLink(value: NoteRoute.series(group.series)) {
          VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(eventTitle(group.series.title))
              .font(.headline)
            if let latest = group.notes.first {
              Text(
                "\(Text("\(group.notes.count) Notes")) · latest \(latest.recordedAt, format: .dateTime.month().day())"
              )
              .font(.subheadline)
              .foregroundStyle(.secondary)
            }
          }
        }
        .selectionDisabled()
      }
    }
  }

  fileprivate static func title(of day: Date, calendar: Calendar = .current) -> String {
    if calendar.isDateInToday(day) { return String(localized: "Today") }
    if calendar.isDateInYesterday(day) { return String(localized: "Yesterday") }
    return day.formatted(.dateTime.weekday(.wide).month().day())
  }
}
