import DesignKit
import NoteKit
import SwiftUI
import WidgetKit

@main
struct WristNoteWidgets: WidgetBundle {
  var body: some Widget {
    RecordComplication()
    StartMemoControl()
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
    .configurationDisplayName(LocalizedStringResource("Record"))
    .description(LocalizedStringResource("Start a Recording."))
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

/// The record control on the watch face: the voice ring at rest around a
/// lime microphone, as on the Watch's home screen (DESIGN.md). Lime, not red:
/// the microphone is off until the tap.
struct RecordComplicationView: View {
  @Environment(\.widgetFamily) private var family

  var body: some View {
    switch family {
    case .accessoryInline:
      Label("Record", systemImage: "mic.fill")
    case .accessoryRectangular:
      // Also what the Smart Stack shows.
      HStack(spacing: Spacing.s) {
        RestingRing()
          .frame(width: VoiceRing.complicationDiameter, height: VoiceRing.complicationDiameter)
        VStack(alignment: .leading, spacing: Spacing.xxs) {
          Text("Record")
            .font(.headline)
            .widgetAccentable()
          Text("Start a Recording")
            .font(.caption)
            .foregroundStyle(.secondary)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
    case .accessoryCorner:
      Image(systemName: "mic.fill")
        .font(.title3)
        .widgetAccentable()
        .widgetLabel("Record")
        .accessibilityLabel(Text("Record"))
    default:
      ZStack {
        AccessoryWidgetBackground()
        RestingRing()
          .padding(Spacing.xxs)
      }
      .accessibilityLabel(Text("Record"))
    }
  }
}

/// The voice ring at rest with the microphone in it, accented so it takes the
/// watch face's tint in tinted and vibrant faces.
private struct RestingRing: View {
  var body: some View {
    ZStack {
      Circle()
        .strokeBorder(lineWidth: 3)
        .foregroundStyle(Palette.accent)
        .widgetAccentable()
      Image(systemName: "mic.fill")
        .font(.body.weight(.semibold))
    }
  }
}
