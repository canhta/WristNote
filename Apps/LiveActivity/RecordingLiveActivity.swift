import ActivityKit
import AppIntents
import DesignKit
import NoteKit
import SwiftUI
import WidgetKit

@main
struct WristNoteLiveActivities: WidgetBundle {
  var body: some Widget {
    RecordingLiveActivity()
  }
}

/// A Recording on the Lock Screen and in the Dynamic Island (DESIGN.md, Live
/// Activity): where it is and how long it has run. Red only while the
/// microphone is on. A Recording on this iPhone offers Pause or Resume and
/// Stop; a Watch Recording only shows that its audio is arriving, because
/// the Watch keeps control (PRD C4).
struct RecordingLiveActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
      LockScreenView(attributes: context.attributes, glance: context.state)
        .padding(Spacing.l)
        .activityBackgroundTint(nil)
        .activitySystemActionForegroundColor(Palette.live)
    } dynamicIsland: { context in
      let glance = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          PhaseGlyph(glance: glance)
            .font(.title2)
        }
        DynamicIslandExpandedRegion(.trailing) {
          TimeText(glance: glance)
            .font(Typography.liveNumerals(.title2))
            .frame(maxWidth: 96, alignment: .trailing)
        }
        DynamicIslandExpandedRegion(.center) {
          PhaseTitle(attributes: context.attributes, glance: glance)
            .font(.headline)
            .lineLimit(1)
        }
        DynamicIslandExpandedRegion(.bottom) {
          if context.attributes.source == .iPhone {
            Controls(glance: glance)
          } else {
            WatchArrival(glance: glance)
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
      } compactLeading: {
        PhaseGlyph(glance: glance)
      } compactTrailing: {
        TimeText(glance: glance)
          .font(Typography.liveNumerals(.footnote))
          .frame(maxWidth: 52)
      } minimal: {
        // The time, as Timer's minimal view shows; the glyph once there is none.
        if glance.timerStart != nil || glance.recordedMilliseconds > 0 {
          TimeText(glance: glance)
            .font(Typography.liveNumerals(.caption2))
            .minimumScaleFactor(0.6)
        } else {
          PhaseGlyph(glance: glance)
        }
      }
      .keylineTint(glance.phase == .recording ? Palette.live : nil)
    }
  }
}

private struct LockScreenView: View {
  let attributes: RecordingActivityAttributes
  let glance: RecordingGlance

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.m) {
      HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
        PhaseGlyph(glance: glance)
        VStack(alignment: .leading, spacing: Spacing.xxs) {
          PhaseTitle(attributes: attributes, glance: glance)
            .font(.headline)
          if attributes.source == .watch {
            WatchArrival(glance: glance)
              .font(.footnote)
              .foregroundStyle(.secondary)
          } else if let name = attributes.mode.wearerName() {
            Text(name)
              .font(.footnote)
              .foregroundStyle(.secondary)
          }
        }
        Spacer(minLength: Spacing.s)
        TimeText(glance: glance)
          .font(Typography.liveNumerals(.title))
          .frame(maxWidth: 120, alignment: .trailing)
      }
      if attributes.source == .iPhone {
        Controls(glance: glance)
      }
    }
  }
}

/// The microphone, red while it is on; the state's glyph otherwise.
private struct PhaseGlyph: View {
  let glance: RecordingGlance

  var body: some View {
    switch glance.phase {
    case .recording:
      Image(systemName: "mic.fill").foregroundStyle(Palette.live)
    case .paused:
      Image(systemName: "pause.fill").foregroundStyle(Palette.accent)
    case .interrupted:
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.attention)
    case .processing:
      Image(systemName: "circle.dotted").foregroundStyle(.secondary)
    case .waiting:
      Image(systemName: "clock").foregroundStyle(.secondary)
    case .ready:
      Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.accent)
    case .failed:
      Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.attention)
    }
  }
}

private struct PhaseTitle: View {
  let attributes: RecordingActivityAttributes
  let glance: RecordingGlance

  var body: some View {
    switch glance.phase {
    case .recording:
      attributes.source == .watch ? Text("Recording on Apple Watch") : Text("Recording")
    case .paused: Text("Paused")
    case .interrupted: Text("Interrupted")
    case .processing: Text("Processing")
    case .waiting: Text("Waiting to process")
    case .ready: Text("Note ready")
    case .failed: Text("The Recording is safe on your iPhone.")
    }
  }
}

/// The elapsed time as a system timer text, so the activity needs no update
/// each second: running while the microphone is on, held at the recorded
/// time while paused or interrupted.
private struct TimeText: View {
  let glance: RecordingGlance

  /// Any fixed date: a held timer is this plus the recorded time.
  private static let anchor = Date(timeIntervalSinceReferenceDate: 0)

  var body: some View {
    if let start = glance.timerStart {
      Text(timerInterval: start...Date.distantFuture, countsDown: false, showsHours: false)
        .monospacedDigit()
    } else if glance.recordedMilliseconds > 0 {
      Text(
        timerInterval: Self.anchor...Date.distantFuture,
        pauseTime: Self.anchor.addingTimeInterval(Double(glance.recordedMilliseconds) / 1000),
        countsDown: false, showsHours: false
      )
      .monospacedDigit()
      .foregroundStyle(.secondary)
    }
  }
}

/// That a Watch Recording's audio is reaching the iPhone, and how recently.
private struct WatchArrival: View {
  let glance: RecordingGlance

  var body: some View {
    if let lastAudioAt = glance.lastAudioAt, !glance.isOver {
      Text("Audio received \(Text(lastAudioAt, style: .relative)) ago")
    } else if glance.isOver {
      Text("Open WristNote to read it.")
    }
  }
}

/// Pause or Resume, and Stop, for a Recording on this iPhone.
private struct Controls: View {
  let glance: RecordingGlance

  var body: some View {
    HStack(spacing: Spacing.m) {
      switch glance.phase {
      case .recording:
        Button(intent: PauseRecordingIntent()) {
          Label("Pause", systemImage: "pause.fill")
            .frame(maxWidth: .infinity)
        }
        .tint(Palette.accent)
        Button(intent: StopRecordingIntent()) {
          Label("Stop", systemImage: "stop.fill")
            .frame(maxWidth: .infinity)
        }
        .tint(Palette.live)
      case .paused, .interrupted:
        Button(intent: ResumeRecordingIntent()) {
          Label("Resume", systemImage: "mic.fill")
            .frame(maxWidth: .infinity)
        }
        .tint(Palette.accent)
        Button(intent: StopRecordingIntent()) {
          Label("Stop", systemImage: "stop.fill")
            .frame(maxWidth: .infinity)
        }
        .tint(.secondary)
      case .processing, .waiting, .ready, .failed:
        EmptyView()
      }
    }
    .buttonStyle(.bordered)
    .labelStyle(.titleAndIcon)
    .font(.subheadline.weight(.semibold))
  }
}
