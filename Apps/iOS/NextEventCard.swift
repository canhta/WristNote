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
      Label(starts, systemImage: "calendar")
        .font(.subheadline.weight(.medium))
        .foregroundStyle(Palette.accent)
      Text(event.title.isEmpty ? "Untitled event" : event.title)
        .font(.title3.bold())
      Text(
        "\(event.start.formatted(date: .omitted, time: .shortened)) to \(event.end.formatted(date: .omitted, time: .shortened))"
          + (event.attendees.isEmpty ? "" : " · \(event.attendees.count) invited")
      )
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
          Text(promptSent ? "Sent to Your Watch" : "Record on Watch")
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

  private var starts: String {
    event.start <= .now
      ? "Happening now" : "Next event, \(event.start.formatted(.relative(presentation: .named)))"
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
