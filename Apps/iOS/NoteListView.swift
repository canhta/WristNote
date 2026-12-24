import CaptureKit
import DesignKit
import EngineKit
import NoteKit
import PipelineKit
import SwiftData
import SwiftUI

/// The Notes day by day, or by Series, under what needs the Wearer first
/// (DESIGN.md, iPhone Notes): a setup problem as one row, the calendar event
/// starting within the hour, and the open to-dos that come up next.
struct NoteListView: View {
  @Query(sort: \Note.recordedAt, order: .reverse) private var everyNote: [Note]
  @Environment(RecordingPlayer.self) private var player
  @State private var isOnboarding = false
  @State private var isShowingSettings = false
  @State private var settingsPath: [SettingsPage] = []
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
  @Environment(EngineSetup.self) private var engineSetup
  @Environment(CalendarSetupModel.self) private var calendarSetup
  @Environment(NextEventModel.self) private var nextEvent
  @Environment(RecordingSession.self) private var recording
  @Environment(AudioImportModel.self) private var imports
  @State private var isImporting = false
  /// The record screen is up; swiped down, `RecordingBar` stands for it.
  @State private var isRecordScreenOpen = false
  /// The remedy whose screen is open over the Notes.
  @State private var openRemedy: SetupRemedy?
  /// A link, such as a notification's, opened the app, until it is left.
  @State private var openedByLink = false
  @Environment(Deletions.self) private var deletions
  @Environment(\.undoManager) private var undoManager

  #if DEBUG
    init() {
      _searchText = State(initialValue: DebugLaunch.current.search)
      _filter = State(initialValue: DebugLaunch.current.filter)
    }
  #endif

  /// Onboarding for a new Wearer; later, the remedy once for each problem
  /// that keeps Notes waiting (the setup row stays), and only over the bare
  /// list: never over a Note, and never when a link or a notification opened
  /// the app.
  private func showPrompt() async {
    #if DEBUG
      if DebugLaunch.current.suppressesPrompts { return }
    #endif
    guard onboarding.isFinished else {
      isOnboarding = true
      return
    }
    guard scenePhase == .active else { return }
    // The link that opened the app arrives a moment after the app is active.
    guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
    let block = engineSetup.block
    let isFree =
      !openedByLink && path.isEmpty && !isShowingSettings && !isOnboarding && openRemedy == nil
      && !editMode.isEditing && recording.screen == .ready && recording.problem == nil
    if onboarding.asksForSetup(
      of: block, mayAsk: isFree && notes.contains { $0.status == .queued })
    {
      openRemedy = block?.remedy
    }
  }

  /// The open Recording is in its bar, and is a Note only once it ends.
  private var storedNotes: [Note] { everyNote.filter { $0.id != recording.openNoteID } }

  /// Every Note the screen can list, before a search or filter.
  private var notes: [Note] { deletions.listed(storedNotes) }

  /// The Notes whose screen can be open: any not deleted, whatever its status.
  private var openable: [Note] { storedNotes.filter { !deletions.isHidden($0) } }

  /// Bound only while selecting: otherwise the row of the Note opened last
  /// would stay selected.
  private var rowSelection: Binding<Set<UUID>>? { editMode.isEditing ? $selection : nil }

  private var search: NoteSearch { NoteSearch(text: searchText, mode: filter.mode) }

  var body: some View {
    let results = deletions.listed(storedNotes, for: search)
    let upNextToDos = deletions.upNext(
      in: storedNotes, keeping: Set(upNextShown).subtracting(upNextLeft))
    NavigationStack(path: $path) {
      ScrollViewReader { proxy in
        List(selection: rowSelection) {
          // Before the first Note, the empty state asks for the key itself.
          if search.isEmpty, let block = engineSetup.block, !leadsWithKeySetup {
            Section { setupRow(block) }
          }
          // Hidden while selecting, so no tick looks like a selection circle.
          if search.isEmpty, !editMode.isEditing, let event = nextEvent.event,
            event.start <= now.addingTimeInterval(NextEventRow.lead)
          {
            Section {
              NextEventRow(
                event: event, promptSent: nextEvent.promptSent,
                record: nextEvent.reachesWatch ? { nextEvent.recordOnWatch() } : nil
              )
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
        .task(id: imports.queue.imported) {
          guard let noteID = imports.queue.imported else { return }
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
        .onChange(of: openable.map(\.persistentModelID)) { _, ids in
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
          .safeAreaBar(edge: .bottom) { bottomLines(saysPlayback: route.note == nil) }
        }
        .task(id: calendarSetup.isOn) { await nextEvent.refresh() }
        .onChange(of: scenePhase) {
          if scenePhase == .active {
            Task { await nextEvent.refresh() }
          } else if scenePhase == .background {
            openedByLink = false
          }
        }
        .task(id: scenePhase) { await showPrompt() }
        .sheet(isPresented: $isOnboarding) {
          OnboardingView()
        }
        .sheet(isPresented: $isShowingSettings) {
          SettingsView(path: $settingsPath)
        }
        .onOpenURL { url in
          openedByLink = true
          // An audio file shared into WristNote, from Voice Memos or Files.
          if url.isFileURL {
            imports.add(url)
          } else if let noteID = NoteLink.noteID(in: url),
            let note = openable.first(where: { $0.id == noteID })
          {
            isShowingSettings = false
            path = [.note(note)]
            // Over the Note only what the link asks for: a setup sheet that
            // was open goes.
            openRemedy = NoteLink.remedy(in: url)
          }
        }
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
            // While a Recording is open its bar is here instead.
            if recording.screen == .ready {
              ToolbarItem(placement: .bottomBar) {
                RecordMenu { isImporting = true }
              }
            }
          }
        }
        .fileImporter(
          isPresented: $isImporting, allowedContentTypes: AudioImportModel.contentTypes,
          allowsMultipleSelection: false
        ) { result in
          switch result {
          case .success(let urls): urls.forEach(imports.add)
          case .failure: imports.pickerFailed()
          }
        }
        .alert(
          Text(imports.queue.problem?.title ?? "Can’t Import This File"),
          isPresented: Binding(
            get: { imports.queue.problem != nil }, set: { if !$0 { imports.queue.problem = nil } })
        ) {
          // No actions: the system's own OK, in the interface language.
        } message: {
          if let problem = imports.queue.problem { Text(problem.words) }
        }
        .safeAreaBar(edge: .bottom) { bottomLines(saysPlayback: true) }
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
            if DebugLaunch.current.showsFixtureButton { FixtureRecordingButton() }
          }
        #endif
      }
    }
    // On the stack, not the list: the list comes back with every Back. The
    // record screen opens with each Recording and closes after its Undo
    // window; in between the Wearer opens and closes it.
    .onChange(of: recording.screen == .ready) { _, isReady in
      isRecordScreenOpen = !isReady
    }
    .sheet(isPresented: $isRecordScreenOpen) {
      PhoneRecordView()
    }
    .remedySheet($openRemedy)
    .environment(\.openRemedy, $openRemedy)
    #if DEBUG
      .modifier(
        DebugLaunchActions(
          path: $path, remedy: $openRemedy, isOnboarding: $isOnboarding,
          openSettings: openSettings))
    #endif
  }
  /// Above the bottom bar of every screen in the stack: Undo for what was
  /// just deleted, then the import under way, a problem recording or
  /// playing, or for 6 seconds what became of the Recording that just ended;
  /// last, nearest the thumb, the Recording that is open.
  /// A Note's screen says itself why its Recording can't play.
  private func bottomLines(saysPlayback: Bool) -> some View {
    VStack(spacing: Spacing.s) {
      if let offer = deletions.offer {
        DeletionUndoBar(offer: offer) { deletions.undo() }
          .id(offer.id)
          .transition(motion.transition)
      }
      if let name = imports.queue.importing {
        ImportProgressLine(name: name, fraction: imports.queue.fraction) { imports.queue.cancel() }
      } else if let problem = recording.problem ?? (saysPlayback ? player.problem : nil) {
        ProblemLabel(problem)
          .font(.footnote)
          .padding(Spacing.l)
          .glassEffect(.regular, in: .rect(cornerRadius: Radius.card))
      } else if let notice = recording.notice {
        Text(notice)
          .font(.footnote)
          .padding(Spacing.l)
          .glassEffect(.regular, in: .rect(cornerRadius: Radius.card))
          .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            AccessibilityNotification.Announcement(String(localized: notice)).post()
            guard (try? await Task.sleep(for: .seconds(6))) != nil else { return }
            recording.dismissNotice()
          }
      }
      if recording.screen != .ready {
        RecordingBar { isRecordScreenOpen = true }
          .transition(motion.transition)
      }
    }
    .padding(.horizontal, Spacing.l)
    .animation(motion.animation(.state), value: recording.screen)
    .animation(motion.animation(.reveal), value: deletions.offer)
  }

  /// A deleted Note's audio stops with it, and it is no longer selected; its
  /// screen closes as `openable` changes.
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

  /// What unblocks the Engine, as one row that opens its remedy, as a
  /// Settings row does: its words, and a chevron trailing. A problem is in
  /// attention orange with the warning glyph; a step of setup in the label
  /// colour.
  fileprivate func setupRow(_ block: EngineSelection.Block) -> some View {
    Button {
      openRemedy = block.remedy
    } label: {
      HStack(spacing: Spacing.s) {
        let label = Label(
          block.setupTitle(),
          systemImage: block.isProblem ? "exclamationmark.triangle" : block.remedy.systemImage)
        // A list's own label wraps under its glyph at accessibility sizes.
        Group {
          if dynamicTypeSize.isAccessibilitySize {
            label.labelStyle(.tight)
          } else {
            label
          }
        }
        .symbolVariant(.fill)
        .foregroundStyle(
          block.isProblem ? AnyShapeStyle(Palette.attention) : AnyShapeStyle(.primary)
        )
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
        Button(SetupRemedy.addKey.title()) { openRemedy = .addKey }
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
