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

  var title: String {
    switch self {
    case .all: "All"
    case .memo: "Memos"
    case .meeting: "Meetings"
    case .lecture: "Lectures"
    case .series: "Series"
    }
  }
}

/// The filter chips under the navigation title.
struct NoteFilterBar: View {
  @Binding var selection: NoteFilter

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 6) {
        ForEach(NoteFilter.allCases, id: \.self) { filter in
          chip(filter)
        }
      }
      .padding(.horizontal)
    }
  }

  private func chip(_ filter: NoteFilter) -> some View {
    let isSelected = selection == filter
    return Button(filter.title) { selection = filter }
      .font(.subheadline.weight(isSelected ? .semibold : .regular))
      .padding(.horizontal, 10)
      .padding(.vertical, 7)
      .foregroundStyle(isSelected ? Color.white : Color.primary)
      .background(isSelected ? Color.accentColor : Color(.secondarySystemFill), in: .capsule)
      // The capsule stays small; the tap area is the HIG's 44 pt.
      .frame(minHeight: 44)
      .contentShape(.rect)
      .buttonStyle(.plain)
      .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}
