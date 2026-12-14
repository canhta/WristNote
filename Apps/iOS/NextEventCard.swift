import PipelineKit
import SwiftUI

/// The next calendar event with a shortcut to record it from the wrist.
struct NextEventCard: View {
  let event: CalendarEvent
  let promptSent: Bool
  let record: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(starts)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.secondary)
      Text(event.title.isEmpty ? "Untitled event" : event.title)
        .font(.title3.bold())
      Text(
        "\(event.start.formatted(date: .omitted, time: .shortened)) to \(event.end.formatted(date: .omitted, time: .shortened))"
          + (event.attendees.isEmpty ? "" : " · \(event.attendees.count) invited")
      )
      .font(.subheadline)
      .foregroundStyle(.secondary)
      Button(promptSent ? "Sent to Your Watch" : "Record on Watch", systemImage: "applewatch") {
        record()
      }
      .buttonStyle(.borderedProminent)
      .disabled(promptSent)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, 4)
  }

  private var starts: String {
    event.start <= .now
      ? "Happening now" : "Next event, \(event.start.formatted(.relative(presentation: .named)))"
  }
}
