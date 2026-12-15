import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// The next calendar event with a shortcut to record it from the wrist.
struct NextEventCard: View {
  let event: CalendarEvent
  let promptSent: Bool
  let record: () -> Void
  @Environment(TemplatesModel.self) private var templates

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      Label {
        starts
      } icon: {
        Image(systemName: "calendar")
      }
      .font(.subheadline.weight(.medium))
      .foregroundStyle(Palette.accent)
      Text(eventTitle(event.title))
        .font(.title3.bold())
      hours
        .font(.subheadline)
        .foregroundStyle(.secondary)
      templateMenu
      Button {
        record()
      } label: {
        // Icon and title drawn explicitly: as a Label in a prominent button the
        // glyph took the ink tint and vanished into the ink fill, leaving a gap
        // before the title. White on the ink fill; once sent the button is
        // disabled on a pale grey, where white would wash out, so secondary.
        HStack(spacing: Spacing.s) {
          Image(systemName: "applewatch")
          if promptSent {
            Text("Sent to Your Watch")
          } else {
            Text("Record on Watch")
          }
        }
        .foregroundStyle(promptSent ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white))
      }
      .buttonStyle(.glassProminent)
      .tint(Palette.accentFill)
      .disabled(promptSent)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Spacing.xs)
  }

  /// The Template this event's Note will be written with, and a way to pick
  /// another for this event alone.
  private var templateMenu: some View {
    let predicted = templates.predicted(for: event)
    return VStack(alignment: .leading, spacing: Spacing.xs) {
      Menu {
        Picker(
          selection: Binding(
            get: { predicted.template.id },
            set: { templates.choose($0, for: event) })
        ) {
          ForEach(templates.all) { Text($0.name).tag($0.id) }
        } label: {
          Text(template: "Template")
        }
      } label: {
        HStack(spacing: Spacing.s) {
          Image(systemName: "doc.text")
          Text(template: "Template: \(predicted.template.name)")
          Image(systemName: "chevron.up.chevron.down")
            .font(.caption)
        }
      }
      .buttonStyle(.glass)
      predicted.source.explanation
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
  }

  private var starts: Text {
    event.start <= .now
      ? Text("Happening now")
      : Text("Next event, \(event.start, format: .relative(presentation: .named))")
  }

  /// When the event starts and ends, and how many people are invited.
  private var hours: Text {
    let time = Date.FormatStyle(date: .omitted, time: .shortened)
    let range = Text("\(event.start, format: time) to \(event.end, format: time)")
    guard !event.attendees.isEmpty else { return range }
    return Text("\(range) · \(Text("\(event.attendees.count) invited"))")
  }
}

extension TemplateSource {
  /// Why a Template was predicted, for the line under the Template menu.
  fileprivate var explanation: Text {
    switch self {
    case .note: Text(template: "You chose this for this event.")
    case .oneOff: Text(template: "You chose this for this event.")
    case .series: Text(template: "The default of this event's Series.")
    case .rule: Text(template: "Picked by one of your Rules.")
    case .mode: Text(template: "Your default for Meetings.")
    case .default: Text(template: "The usual Note. Pick another for this event if you like.")
    }
  }
}
