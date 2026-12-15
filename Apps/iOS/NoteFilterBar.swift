import DesignKit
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

/// The filter chips under the navigation title. The selected chip is inked:
/// ink text on an ink tint, bold, so it reads in every appearance.
struct NoteFilterBar: View {
  @Binding var selection: NoteFilter

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: Spacing.s) {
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
      .padding(.horizontal, Spacing.m)
      .padding(.vertical, Spacing.s - 1)
      .foregroundStyle(isSelected ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.primary))
      .background(
        isSelected ? AnyShapeStyle(Palette.selectedFill) : AnyShapeStyle(.fill.secondary),
        in: .capsule
      )
      // The capsule stays small; the tap area is the HIG's 44 pt.
      .frame(minHeight: 44)
      .contentShape(.rect)
      .buttonStyle(.plain)
      .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}
