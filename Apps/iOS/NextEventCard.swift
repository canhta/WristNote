import DesignKit
import PipelineKit
import SwiftUI

/// The next calendar event with a shortcut to record it from the wrist.
struct NextEventCard: View {
  let event: CalendarEvent
  let promptSent: Bool
  let record: () -> Void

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
      Button {
        record()
      } label: {
        // Icon and title drawn explicitly in white: as a Label in a prominent
        // button the glyph took the ink tint and vanished into the ink fill,
        // leaving a gap before the title.
        HStack(spacing: Spacing.s) {
          Image(systemName: "applewatch")
          Text(promptSent ? "Sent to Your Watch" : "Record on Watch")
        }
        .foregroundStyle(.white)
      }
      .buttonStyle(.glassProminent)
      .tint(Palette.accentFill)
      .disabled(promptSent)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Spacing.xs)
  }

  private var starts: String {
    event.start <= .now
      ? "Happening now" : "Next event, \(event.start.formatted(.relative(presentation: .named)))"
  }
}
