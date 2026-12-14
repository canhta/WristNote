import SwiftUI
import WidgetKit

@main
struct WristNoteWidgets: WidgetBundle {
  var body: some Widget {
    LaunchComplication()
  }
}

/// A watch-face complication that opens WristNote.
struct LaunchComplication: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "LaunchComplication", provider: LaunchProvider()) { _ in
      LaunchComplicationView()
        .containerBackground(.fill.tertiary, for: .widget)
    }
    .configurationDisplayName("WristNote")
    .description("Open WristNote.")
    .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline])
  }
}

struct LaunchEntry: TimelineEntry {
  let date: Date
}

struct LaunchProvider: TimelineProvider {
  func placeholder(in context: Context) -> LaunchEntry {
    LaunchEntry(date: .now)
  }

  func getSnapshot(in context: Context, completion: @escaping @Sendable (LaunchEntry) -> Void) {
    completion(LaunchEntry(date: .now))
  }

  func getTimeline(
    in context: Context,
    completion: @escaping @Sendable (Timeline<LaunchEntry>) -> Void
  ) {
    completion(Timeline(entries: [LaunchEntry(date: .now)], policy: .never))
  }
}

struct LaunchComplicationView: View {
  @Environment(\.widgetFamily) private var family

  var body: some View {
    switch family {
    case .accessoryInline:
      Label("WristNote", systemImage: "waveform")
    default:
      Image(systemName: "waveform")
        .font(.title2)
        .widgetAccentable()
    }
  }
}
