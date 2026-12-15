import NoteKit
import SwiftUI
import WidgetKit

@main
struct WristNoteWidgets: WidgetBundle {
  var body: some Widget {
    RecordComplication()
    StartQuickMemoControl()
    StartMeetingControl()
    StartLectureControl()
    ToggleRecordingControl()
  }
}

/// A watch-face complication that starts a Recording: a tap opens WristNote
/// through a `StartRequest` link, and the app starts recording.
struct RecordComplication: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "RecordComplication", provider: RecordProvider()) { _ in
      RecordComplicationView()
        .widgetURL(StartRequest(mode: .auto).url)
        .containerBackground(.fill.tertiary, for: .widget)
    }
    .configurationDisplayName("Record")
    .description("Start a Recording.")
    .supportedFamilies([
      .accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular,
    ])
  }
}

struct RecordEntry: TimelineEntry {
  let date: Date
}

struct RecordProvider: TimelineProvider {
  func placeholder(in context: Context) -> RecordEntry {
    RecordEntry(date: .now)
  }

  func getSnapshot(in context: Context, completion: @escaping @Sendable (RecordEntry) -> Void) {
    completion(RecordEntry(date: .now))
  }

  func getTimeline(
    in context: Context,
    completion: @escaping @Sendable (Timeline<RecordEntry>) -> Void
  ) {
    completion(Timeline(entries: [RecordEntry(date: .now)], policy: .never))
  }
}

struct RecordComplicationView: View {
  @Environment(\.widgetFamily) private var family

  var body: some View {
    switch family {
    case .accessoryInline:
      Label("Record", systemImage: "mic.fill")
    case .accessoryRectangular:
      // Also what the Smart Stack shows.
      VStack(alignment: .leading, spacing: 2) {
        Label("Record", systemImage: "mic.fill")
          .font(.headline)
          .widgetAccentable()
        Text("Start a Recording")
          .font(.caption)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
    default:
      Image(systemName: "mic.fill")
        .font(.title2)
        .widgetAccentable()
        .accessibilityLabel("Record")
    }
  }
}
