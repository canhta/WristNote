import NoteKit
import SwiftUI

/// What the home screen lists: every Note by day, one Mode's Notes by day,
/// or the Notes that belong to a Series grouped by Series.
enum NoteFilter: Hashable, CaseIterable {
  case all
  case memo
  case meeting
  case lecture
  case series

  /// The Mode the Notes must have; nil for every Mode.
  var mode: Mode? {
    switch self {
    case .all, .series: nil
    case .memo: .memo
    case .meeting: .meeting
    case .lecture: .lecture
    }
  }

  var title: LocalizedStringKey {
    switch self {
    case .all: "All"
    case .memo: "Memos"
    case .meeting: "Meetings"
    case .lecture: "Lectures"
    case .series: "Series"
    }
  }

  /// What the list says when the filter finds no Notes.
  var emptyTitle: LocalizedStringKey {
    switch self {
    case .all: "No Notes"
    case .memo: "No Memos"
    case .meeting: "No Meetings"
    case .lecture: "No Lectures"
    case .series: "No Series"
    }
  }
}

/// The Notes screen's More menu beside Settings, as Notes has it: Select
/// Notes first, for deleting several, then which Notes the list shows.
/// Finding is the Wearer's last priority, so the filter stays out of the
/// list; a filter that is on names the screen.
struct NoteListMoreMenu: View {
  @Binding var filter: NoteFilter
  let select: () -> Void

  var body: some View {
    Menu {
      Button("Select Notes", systemImage: "checkmark.circle", action: select)
      Picker("Show", selection: $filter) {
        ForEach(NoteFilter.allCases, id: \.self) { filter in
          Text(filter.title).tag(filter)
        }
      }
      .pickerStyle(.inline)
    } label: {
      Label("More", systemImage: "ellipsis")
    }
    .accessibilityValue(Text(filter.title))
  }
}
