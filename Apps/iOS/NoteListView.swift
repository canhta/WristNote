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
  @Query(sort: \Note.recordedAt, order: .reverse) private var storedNotes: [Note]
  @Environment(RecordingPlayer.self) private var player
  @State private var isOnboarding = false
  @State private var isSettingUpEngine = false
  @State private var isShowingSettings = false
  @State private var settingsPath: [SettingsPage] = []
  #if DEBUG
    @State private var isShowingTemplateEditor = false
  #endif
  /// The visible height of the list, which centres the first empty state.
  @State private var listHeight: CGFloat = 0
  @State private var emptyHeight: CGFloat = 0
  @State private var path: [NoteRoute] = []
  @State private var searchText = ""
  @State private var filter = NoteFilter.all
  @State private var actions = NoteActions()
  @State private var selection = Set<UUID>()
  @State private var editMode = EditMode.inactive
  /// The to-dos Up Next showed last, and those ticked there whose moment
  /// has passed: a ticked to-do stays in place a moment before it leaves,
  /// as in Reminders, and a second tap takes the tick back.
  @State private var upNextShown: [PersistentIdentifier] = []
  @State private var upNextLeft: Set<PersistentIdentifier> = []
  /// The minute the next event's lead is measured from.
  @State private var now = Date.now
  @Namespace private var zoom
  @Environment(\.motionPolicy) private var motion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @Environment(\.scenePhase) private var scenePhase
  @Environment(OnboardingModel.self) private var onboarding
  @Environment(EngineSetupModel.self) private var engineSetup
  @Environment(CalendarSetupModel.self) private var calendarSetup
  @Environment(NextEventModel.self) private var nextEvent
  @Environment(RecordingSession.self) private var recording
  @Environment(AudioImportModel.self) private var imports
  @State private var isImporting = false
  @Environment(\.noteCommands) private var commands
  @Environment(Deletions.self) private var deletions
  @Environment(\.undoManager) private var undoManager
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
        || ProcessInfo.processInfo.arguments.contains("-openEngineSettings")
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
      if engineSetup.block == .openAIKeyNeeded || engineSetup.block == .openAIAgreementNeeded {
        isSettingUpEngine = true
      } else {
        openSettings()
      }
    case nil: break
    }
  }

  /// The Notes, less those deleted and waiting out their Undo.
  private var notes: [Note] { storedNotes.filter { !deletions.isHidden($0) } }

  private var search: NoteSearch { NoteSearch(text: searchText, mode: filter.mode) }

  var body: some View {
    // A search looks in what the Notes say, so it finds ready Notes only. A
    // Note in which nothing was heard is not listed; it is being deleted.
    let results = search.results(from: notes).filter {
      (search.isEmpty || $0.status == .ready) && !$0.heardNothing
    }
    let upNextToDos = ToDoOrder.upNext(
      in: notes, keeping: Set(upNextShown).subtracting(upNextLeft)
    ).filter { !deletions.isHidden($0) }
    NavigationStack(path: $path) {
      ScrollViewReader { proxy in
        List(selection: $selection) {
          // Before the first Note, the empty state asks for the key itself.
          if search.isEmpty && (engineSetup.cannotReadKey || engineSetup.block != nil)
            && !leadsWithKeySetup
          {
            Section { engineAction }
          }
          // Hidden while selecting, so no tick looks like a selection circle.
          if search.isEmpty, !editMode.isEditing, let event = nextEvent.event,
            event.start <= now.addingTimeInterval(NextEventRow.lead)
          {
            Section {
              NextEventRow(event: event, promptSent: nextEvent.promptSent) {
                nextEvent.recordOnWatch()
              }
              .selectionDisabled()
            }
          }
          if search.isEmpty && filter == .all && !editMode.isEditing {
            upNext(upNextToDos)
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
              .onGeometryChange(for: CGFloat.self) {
                $0.size.height
              } action: {
                emptyHeight = $0
              }
              // Before the first Note it has the screen: centred, a little high.
              .padding(.vertical, notes.isEmpty ? max(0, listHeight * 0.62 - emptyHeight) / 2 : 0)
          }
          .listRowBackground(Color.clear)
          .selectionDisabled()
        }
        .environment(\.editMode, $editMode)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height
        } action: {
          listHeight = $0
        }
        .noteActions(actions)
        .modifier(
          UpNextLinger(
            toDos: upNextToDos.map(\.persistentModelID),
            ticked: upNextToDos.filter(\.isDone).map(\.persistentModelID),
            shown: $upNextShown, left: $upNextLeft)
        )
        .onChange(of: deletions.hidden) { _, deleted in forget(deleted) }
        // An imported file is filed under its own date, maybe far down: the
        // list goes to it.
        .task(id: imports.imported) {
          guard let noteID = imports.imported else { return }
          filter = .all
          searchText = ""
          // The list shows the new Note a moment after the import ends.
          for _ in 0..<20 where !notes.contains(where: { $0.id == noteID }) {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
          }
          withAnimation(motion.animation(.reveal)) { proxy.scrollTo(noteID, anchor: .center) }
        }
        // Opening a screen is the Wearer's next action, which closes an Undo
        // kept open for VoiceOver or Switch Control.
        .onChange(of: path.count) { old, new in
          if new > old { deletions.wearerMovedOn() }
        }
        .task {
          while !Task.isCancelled {
            now = .now
            try? await Task.sleep(for: .seconds(60))
          }
        }
        .animation(motion.animation(.reveal), value: notes.map(\.statusName))
        .searchableOnceThereAreNotes(!notes.isEmpty, text: $searchText, prompt: "Search")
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
        .navigationDestination(for: NoteRoute.self) { route in
          // Every screen of the stack shows the Undo bar and the import.
          Group {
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
          .safeAreaBar(edge: .bottom) { bottomLines }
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
        .sheet(isPresented: $isShowingSettings) {
          SettingsView(path: $settingsPath)
        }
        .sheet(isPresented: $isSettingUpEngine) {
          EngineSetupView()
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
        #if DEBUG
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
                deletions.delete(
                  notes: notes.filter { selection.contains($0.id) }.map(\.id),
                  undoManager: undoManager)
                editMode = .inactive
              }
              .disabled(selection.isEmpty)
            }
          } else {
            // More and Settings take the app's tint, the label colour: lime is
            // Record's alone (DESIGN.md, Colour).
            if !notes.isEmpty {
              ToolbarItem(placement: .topBarTrailing) {
                NoteListMoreMenu(filter: $filter) {
                  withAnimation { editMode = .active }
                }
              }
            }
            // One Settings screen instead of a button per page (HIG, designing
            // for iOS: limit onscreen controls).
            ToolbarItem(placement: .topBarTrailing) {
              Button("Settings", systemImage: "gearshape") { openSettings() }
            }
            // The search field leads the bottom bar and Record trails it, where
            // Notes puts Compose.
            if notes.isEmpty {
              ToolbarSpacer(.flexible, placement: .bottomBar)
            } else {
              DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
            ToolbarItem(placement: .bottomBar) {
              RecordMenu { isImporting = true }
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
          "Can’t Import This File",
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
        .safeAreaBar(edge: .bottom) { bottomLines }
        .sensoryFeedback(Haptic.deleted.feedback, trigger: deletions.offer) { _, offer in
          offer != nil
        }
        // A filter that is on names the screen, as a mailbox names Mail's: the
        // title keeps its size and place.
        .navigationTitle(filter == .all ? Text("Notes") : Text(filter.title))
        // The title shares the row with Filter and Settings, like Mail: the
        // first screen goes to Up Next and the Notes, not to a word.
        .toolbarTitleDisplayMode(.inlineLarge)
        #if DEBUG
          .toolbar {
            if FixtureRecording.showsButton { FixtureRecordingButton() }
          }
        #endif
      }
    }
    #if DEBUG
      .task { await FixtureShortcuts.run() }
      .task {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains(ProtectionReport.launchArgument) { ProtectionReport.run() }
        if arguments.contains("-openPrivacy") { openSettings(.privacy) }
        if arguments.contains("-openProfile") { openSettings(.profile) }
        if arguments.contains("-openRules") { openSettings(.rules) }
        if arguments.contains("-openEngineSetup") { isSettingUpEngine = true }
        if arguments.contains("-openEngineSettings") { openSettings() }
        if arguments.contains("-openReminders") { openSettings(.reminders) }
        if arguments.contains("-openCalendar") { openSettings(.calendar) }
        if arguments.contains("-openDoubleTap") { openSettings(.doubleTap) }
        if arguments.contains("-openOnboarding") { isOnboarding = true }
        if arguments.contains("-openTemplates") { openSettings(.templates) }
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
  /// Above the bottom bar of every screen in the stack: Undo for what was
  /// just deleted, then the import under way or a problem recording or
  /// playing.
  private var bottomLines: some View {
    VStack(spacing: Spacing.s) {
      if let offer = deletions.offer {
        DeletionUndoBar(offer: offer) { deletions.undo() }
          .id(offer.id)
          .transition(motion.transition)
      }
      if let name = imports.importing {
        ImportProgressLine(name: name, fraction: imports.fraction) { imports.cancel() }
      } else if let problem = recording.problem ?? player.problem {
        ProblemLabel(problem)
          .font(.footnote)
          .padding(Spacing.l)
          .glassEffect(.regular, in: .rect(cornerRadius: Radius.card))
      }
    }
    .padding(.horizontal, Spacing.l)
    .animation(motion.animation(.reveal), value: deletions.offer)
  }

  /// A deleted Note's audio stops with it, and it is no longer selected; its
  /// screen closes as `notes` changes.
  private func forget(_ deleted: Set<Deletions.Deleted>) {
    let noteIDs = Set(
      deleted.compactMap { if case .note(let noteID) = $0 { noteID } else { nil } })
    player.stop(ifPlayingAnyOf: noteIDs)
    selection.subtract(noteIDs)
  }
}

/// Keeps a to-do ticked on Up Next in place for two seconds after the last
/// tick, as Reminders does, then lets it leave; a second tap in that time
/// takes the tick back and keeps it.
private struct UpNextLinger: ViewModifier {
  /// What Up Next shows, and which of it is ticked: identifiers, so a tick
  /// changes what this modifier is given.
  let toDos: [PersistentIdentifier]
  let ticked: [PersistentIdentifier]
  @Binding var shown: [PersistentIdentifier]
  @Binding var left: Set<PersistentIdentifier>
  @Environment(\.motionPolicy) private var motion

  func body(content: Content) -> some View {
    content
      .onChange(of: toDos, initial: true) { _, ids in
        shown = ids
        left.formIntersection(ids)
      }
      .task(id: ticked) {
        guard !ticked.isEmpty, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
        withAnimation(motion.animation(.reveal)) { left.formUnion(ticked) }
      }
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
        // The title and its buttons stay while searching, so the list keeps
        // its top bar and that bar's scroll edge when the search ends.
        .searchPresentationToolbarBehavior(.avoidHidingContent)
    } else {
      self
    }
  }
}

extension NoteListView {
  /// Opens Settings, at its top level or on one page.
  fileprivate func openSettings(_ page: SettingsPage? = nil) {
    settingsPath = page.map { [$0] } ?? []
    isShowingSettings = true
  }

  /// Whether the first empty state leads with the OpenAI key: without it and
  /// with Apple unable to run, Recordings only wait.
  fileprivate var leadsWithKeySetup: Bool {
    notes.isEmpty && engineSetup.block == .openAIKeyNeeded
  }

  /// What unblocks the Engine, as one row: the OpenAI key, or the
  /// Settings, which say what can't run.
  @ViewBuilder fileprivate var engineAction: some View {
    // The Keychain refused to be read: nothing is known to run.
    if engineSetup.cannotReadKey {
      setupRow("Couldn’t Read Your OpenAI Key", problem: true) { openSettings() }
    } else {
      blockAction
    }
  }

  @ViewBuilder private var blockAction: some View {
    switch engineSetup.block {
    case .openAIKeyNeeded:
      setupRow("Add Your OpenAI Key", problem: false) { isSettingUpEngine = true }
    case .openAIAgreementNeeded:
      setupRow("Review What’s Sent to OpenAI", problem: false) { isSettingUpEngine = true }
    case .appleIntelligenceUnavailable:
      setupRow("Can’t Write Notes", problem: true) { openSettings() }
    case .onDeviceTranscriptionUnavailable:
      setupRow("Can’t Transcribe", problem: true) { openSettings() }
    case nil:
      EmptyView()
    }
  }

  /// A setup row that opens where it is fixed, as a Settings row does: its
  /// words, and a chevron trailing. A problem is in attention orange with
  /// the warning glyph; the missing key in the label colour.
  private func setupRow(_ title: LocalizedStringKey, problem: Bool, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      HStack(spacing: Spacing.s) {
        Label(title, systemImage: problem ? "exclamationmark.triangle.fill" : "key.fill")
          .foregroundStyle(problem ? AnyShapeStyle(Palette.attention) : AnyShapeStyle(.primary))
          .frame(maxWidth: .infinity, alignment: .leading)
        Image(systemName: "chevron.forward")
          .font(.footnote.weight(.semibold))
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
      .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .selectionDisabled()
  }

  /// The open to-dos that come up next, across Notes: each ticks off in place
  /// and opens its Note, and names its kind.
  @ViewBuilder fileprivate func upNext(_ toDos: [Item]) -> some View {
    if !toDos.isEmpty {
      Section("Up Next") {
        // Every row names its Note, as Reminders' Scheduled list names each
        // reminder's list.
        ForEach(toDos, id: \.id) { item in
          if let note = item.note {
            ToDoRow(item: item, note: note, player: player, showsNote: true, showsKind: true)
              .selectionDisabled()
          }
        }
      }
    }
  }

  /// What the list says when it shows no Notes: how to make the first one,
  /// that a filter or search found none, or how Series come about.
  @ViewBuilder fileprivate func emptyState(results: [Note]) -> some View {
    // Record is the bar's alone: the empty state never repeats it.
    if leadsWithKeySetup {
      ContentUnavailableView {
        emptyTitle("No OpenAI Key", systemImage: "key.fill")
      } description: {
        Text("Recordings wait safely on this iPhone.")
      } actions: {
        Button("Add Key") { isSettingUpEngine = true }
          .buttonStyle(.bordered)
          .controlSize(.large)
      }
    } else if notes.isEmpty {
      ContentUnavailableView {
        emptyTitle("No Notes Yet", systemImage: "waveform")
      } description: {
        Text("Record here or on Apple Watch.")
      } actions: {
        Button("Import Audio File", systemImage: "square.and.arrow.down") { isImporting = true }
          .labelStyle(.tight)
          .buttonStyle(.bordered)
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

  /// The first empty state's title, under its glyph; at accessibility sizes
  /// the words alone, so its button stays clear of the bottom bar.
  @ViewBuilder private func emptyTitle(_ title: LocalizedStringKey, systemImage: String)
    -> some View
  {
    if dynamicTypeSize.isAccessibilitySize {
      Text(title).bold()
    } else {
      Label(title, systemImage: systemImage)
    }
  }

  @ViewBuilder fileprivate func days(of results: [Note]) -> some View {
    ForEach(NoteTimeline.days(of: results)) { day in
      Section(Self.title(of: day.start)) {
        ForEach(day.notes) { note in
          NoteRow(note: note, player: player, actions: actions, zoom: zoom)
            .tag(note.id)
            .id(note.id)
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
              MetaLine([
                MetaLine.Part(Text("\(group.notes.count) Notes")),
                MetaLine.Part(Text("latest \(latest.recordedAt, format: .dateTime.month().day())")),
              ])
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
