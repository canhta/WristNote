import DesignKit
import NoteKit
import PipelineKit
import SwiftUI

/// The next calendar event with a shortcut to record it from the wrist:
/// when it starts, its title and hours, then one row with Record on Watch,
/// the card's one ink control, and the Template as a compact neutral menu that
/// says inside why that Template was chosen.
struct NextEventCard: View {
  let event: CalendarEvent
  let promptSent: Bool
  let record: () -> Void
  @Environment(TemplatesModel.self) private var templates

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Label {
        starts
      } icon: {
        Image(systemName: "calendar")
      }
      .labelStyle(.tight)
      .font(.footnote.weight(.medium))
      .foregroundStyle(.secondary)
      Text(eventTitle(event.title))
        .font(.headline)
      hours
        .font(.subheadline)
        .foregroundStyle(.secondary)
      // Side by side, or one under the other where they do not fit.
      ViewThatFits(in: .horizontal) {
        HStack(spacing: Spacing.s) { controls }
        VStack(alignment: .leading, spacing: Spacing.s) { controls }
      }
      .padding(.top, Spacing.s)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Spacing.xxs)
  }

  @ViewBuilder private var controls: some View {
    recordButton
    templateMenu
  }

  private var recordButton: some View {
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
      .fixedSize()
      .foregroundStyle(promptSent ? AnyShapeStyle(.secondary) : AnyShapeStyle(.white))
    }
    .buttonStyle(.glassProminent)
    .tint(Palette.accentFill)
    .disabled(promptSent)
  }

  /// The Template this event's Note will be written with, and a way to pick
  /// another for this event alone; the menu says why this one was chosen.
  private var templateMenu: some View {
    let predicted = templates.predicted(for: event)
    return Menu {
      Section {
        Picker(
          selection: Binding(
            get: { predicted.template.id },
            set: { templates.choose($0, for: event) })
        ) {
          ForEach(templates.all) { Text($0.name).tag($0.id) }
        } label: {
          Text(template: "Template")
        }
        .pickerStyle(.inline)
      } header: {
        predicted.source.explanation
      }
    } label: {
      HStack(spacing: Spacing.xs) {
        Image(systemName: "doc.text")
        Text(predicted.template.name)
          .lineLimit(1)
        Image(systemName: "chevron.up.chevron.down")
          .font(.caption)
      }
      .foregroundStyle(.primary)
    }
    .buttonStyle(.glass)
    // Neutral: ink on this card is Record on Watch alone.
    .tint(.primary)
    .accessibilityLabel(Text(template: "Template: \(predicted.template.name)"))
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
