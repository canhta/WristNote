import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// The calendar event starting within the hour, as one row: its title, when
/// it starts (and "Template: …", the one its Note will be written with, when
/// not Standard), and Record on Watch trailing while there is a Watch app to ask,
/// a quiet system button: lime is Record's alone. The row's menu, headed by why, picks another Template for
/// this event.
struct NextEventRow: View {
  let event: CalendarEvent
  let promptSent: Bool
  /// Offers the Recording on the Watch; nil with no Watch app to ask.
  let record: (() -> Void)?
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
      if let record { recordButton(record) }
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
          Text("\(Text(template: "Write the Note With"))\n\(why)")
        } else {
          Text(template: "Write the Note With")
        }
      }
    }
  }

  private func recordButton(_ record: @escaping () -> Void) -> some View {
    Button(action: record) {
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

  /// When it starts, and "Template: …" when it is not the usual one, joined
  /// by a dot that a line break drops.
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
      MetaLine(
        [MetaLine.Part(when), MetaLine.Part(Text(template: "Template: \(template.name)"))],
        wraps: true)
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
    case .series: Text(template: "The default of this event’s Series.")
    case .rule: Text(template: "Picked by one of your Rules.")
    case .mode: Text(template: "Your default for Meetings.")
    case .default: nil
    }
  }
}
