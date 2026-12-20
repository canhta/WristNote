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

/// The filter, a toolbar menu beside Settings: finding is the Wearer's last
/// priority, so it stays out of the list, and a system menu fits every
/// language and text size. Its glyph fills while a filter is on, and the
/// navigation subtitle names it. Select Notes, for deleting several, ends
/// it, as in Notes' own view menu.
struct NoteFilterMenu: View {
  @Binding var selection: NoteFilter
  let select: () -> Void

  var body: some View {
    Menu {
      Picker("Show", selection: $selection) {
        ForEach(NoteFilter.allCases, id: \.self) { filter in
          Text(filter.title).tag(filter)
        }
      }
      .pickerStyle(.inline)
      Button("Select Notes", systemImage: "checkmark.circle", action: select)
    } label: {
      Label(
        "Filter",
        systemImage: selection == .all
          ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
    }
    .accessibilityValue(Text(selection.title))
  }
}
