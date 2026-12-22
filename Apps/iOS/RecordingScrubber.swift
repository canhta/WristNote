import DesignKit
import NoteKit
import SwiftUI

/// The Note's whole Recording, as Voice Memos plays one: play or pause, a
/// scrubber, and the time played over the length. It goes on where it was
/// paused, and a drag moves it, playing or not.
struct RecordingScrubber: View {
  let note: Note
  let player: RecordingPlayer
  /// Where the scrubber was left while nothing is loaded; play starts there.
  @State private var restingPosition: TimeInterval = 0
  /// Where a drag holds the scrubber, until it lets go.
  @State private var dragPosition: TimeInterval?
  @ScaledMetric(relativeTo: .title) private var buttonSize: CGFloat = 36
  /// The play button's hit area, never under the 44 pt minimum.
  private var targetSize: CGFloat { max(buttonSize, 44) }

  private var duration: TimeInterval {
    Double(note.recording?.durationMilliseconds ?? 0) / 1000
  }

  private var isPlaying: Bool { player.playing == .recording(note.id) }

  var body: some View {
    scrubber
  }

  /// Why the Recording can't play, said where its times were, so nothing
  /// under the player moves.
  private var problem: LocalizedStringResource? {
    player.failedPlayback == .recording(note.id) ? player.problem : nil
  }

  private var scrubber: some View {
    TimelineView(.animation(minimumInterval: 0.25, paused: !isPlaying)) { _ in
      let position = dragPosition ?? player.position(of: note.id) ?? restingPosition
      HStack(alignment: .center, spacing: Spacing.m) {
        Button {
          player.playOrPause(note, from: restingPosition)
        } label: {
          Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
            .resizable()
            .symbolRenderingMode(.hierarchical)
            .frame(width: buttonSize, height: buttonSize)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: targetSize, height: targetSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Color.primary)
        .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play Recording"))
        VStack(spacing: 0) {
          Slider(
            value: Binding(get: { position }, set: { dragPosition = $0 }),
            in: 0...max(duration, 0.1)
          ) {
            // Not the play button's name: VoiceOver hears one Play Recording.
            Text("Playback Position")
          } onEditingChanged: { isEditing in
            guard !isEditing, let dragPosition else { return }
            restingPosition = dragPosition
            player.seek(note.id, to: dragPosition)
            self.dragPosition = nil
          }
          .tint(Color.secondary)
          .accessibilityValue(Text("\(Self.time(position)) of \(Self.time(duration))"))
          if let problem {
            ProblemLabel(problem)
              .font(.caption)
              .frame(maxWidth: .infinity, alignment: .leading)
          } else {
            HStack {
              Text(Self.time(position))
              Spacer()
              Text(Self.time(duration))
            }
            .font(Typography.liveNumerals(.caption))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
          }
        }
      }
    }
  }

  private static func time(_ seconds: TimeInterval) -> String {
    Duration.seconds(seconds.rounded(.down)).formatted(.time(pattern: .minuteSecond))
  }
}
