import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// The calendar event starting within the hour, as one row: its title, when
/// it starts (and "Template: …", the one its Note will be written with, when
/// not Standard), and Record on Watch trailing, a quiet system button: lime is
/// Record's alone. The row's menu, headed by why, picks another Template for
/// this event.
struct NextEventRow: View {
  let event: CalendarEvent
  let promptSent: Bool
  let record: () -> Void
  @Environment(TemplatesModel.self) private var templates
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  /// How soon before it starts the event shows on the Notes.
  static let lead: TimeInterval = 3_600

  var body: some View {
    let predicted = templates.predicted(for: event)
    let layout =
      dynamicTypeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.s))
      : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.m))
    layout {
      VStack(alignment: .leading, spacing: Spacing.xxs) {
        Text(eventTitle(event.title))
          .font(.headline)
          .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
          .fixedSize(horizontal: false, vertical: dynamicTypeSize.isAccessibilitySize)
        Label {
          starts(template: predicted.template)
        } icon: {
          Image(systemName: "calendar")
        }
        .labelStyle(.tight)
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: dynamicTypeSize.isAccessibilitySize)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      recordButton
    }
    .contextMenu {
      Section {
        ForEach(templates.all) { template in
          Toggle(
            template.name,
            isOn: Binding(
              get: { predicted.template.id == template.id },
              set: { if $0 { templates.choose(template.id, for: event) } }))
        }
      } header: {
        // A menu header shows one Text: the title, then why on its own line,
        // when something chose it.
        if let why = predicted.source.explanation {
          Text(template: "Write the Note With") + Text(verbatim: "\n") + why
        } else {
          Text(template: "Write the Note With")
        }
      }
    }
  }

  private var recordButton: some View {
    Button {
      record()
    } label: {
      Label {
        if promptSent {
          Text("Sent to Your Watch")
        } else {
          Text("Record on Watch")
        }
      } icon: {
        Image(systemName: "applewatch")
      }
      .labelStyle(.tight)
      .font(.subheadline.weight(.semibold))
      // One line beside the event; at accessibility sizes it sits under it
      // and wraps.
      .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
    }
    .buttonStyle(.bordered)
    .disabled(promptSent)
  }

  /// When it starts, and "Template: …" when it is not the usual one: on one
  /// line joined by a dot, or, when that doesn't fit, the Template on a line
  /// of its own, so no dot is left hanging at a line's end.
  @ViewBuilder private func starts(template: Template) -> some View {
    let when =
      event.start <= .now
      ? Text("Happening now")
      : Text(
        event.start,
        format: Date.RelativeFormatStyle(
          presentation: .named, capitalizationContext: .beginningOfSentence))
    if template.id == .default {
      when
    } else {
      let named = Text(template: "Template: \(template.name)")
      ViewThatFits(in: .horizontal) {
        Text("\(when) · \(named)")
          .lineLimit(1)
        VStack(alignment: .leading, spacing: 0) {
          when
          named
        }
      }
    }
  }
}

extension TemplateSource {
  /// Why a Template was predicted, heading the row's Template menu.
  /// Nil for Standard, which nothing chose.
  fileprivate var explanation: Text? {
    switch self {
    case .note: Text(template: "You chose this for this event.")
    case .oneOff: Text(template: "You chose this for this event.")
    case .series: Text(template: "The default of this event's Series.")
    case .rule: Text(template: "Picked by one of your Rules.")
    case .mode: Text(template: "Your default for Meetings.")
    case .default: nil
    }
  }
}
