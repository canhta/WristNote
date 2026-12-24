import CaptureKit
import DesignKit
import NoteKit
import SwiftUI

/// The open Recording above the bottom bar of whichever screen is open, while
/// its own screen is swiped away (DESIGN.md, iPhone Recording), as Music keeps
/// what plays: the time, the last words heard or the state, then Pause or
/// Resume and Stop; just after Stop, Undo. A tap opens the record screen. At
/// accessibility sizes the words are left to that screen. All of it is in the
/// primary colour: on glass over a list, secondary can't be read.
struct RecordingBar: View {
  let open: () -> Void
  @Environment(RecordingSession.self) private var model
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    HStack(alignment: .center, spacing: Spacing.s) {
      Button(action: open) {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
          HStack(spacing: Spacing.s) {
            if case .recording = model.screen { LiveDot() }
            RecordedTime(screen: model.screen, style: .headline, dimsWhenHeld: false)
          }
          line
            .font(.footnote)
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityHint("Opens the Recording")
      HStack(spacing: Spacing.s) { buttons }
        // The glyphs stay inside their 44 pt; touch and hold shows them large.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .fixedSize()
    }
    .padding(.leading, Spacing.l)
    .padding(.trailing, Spacing.m)
    .padding(.vertical, Spacing.s)
    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Self.radius))
  }

  /// Round ends at one line of time and one of words, corners when taller.
  private static let radius: CGFloat = 30

  /// The state while it waits, else the end of what was heard, else the Mode.
  @ViewBuilder private var line: some View {
    if let state = model.screen.stateWord {
      Text(state)
    } else if case .notSaving = model.screen {
      Text("Not saving")
    } else if dynamicTypeSize.isAccessibilitySize {
      EmptyView()
    } else if let transcript = model.reading.transcript, !transcript.isEmpty {
      // As many whole words as fit.
      ViewThatFits(in: .horizontal) {
        ForEach((1...12).reversed(), id: \.self) { count in
          Text(verbatim: transcript.lastWords(count))
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      // It changes with every word: VoiceOver reads it on the screen itself.
      .accessibilityHidden(true)
    } else if let name = model.mode.wearerName() {
      Text(name)
    } else {
      Text("Recording")
    }
  }

  @ViewBuilder private var buttons: some View {
    switch model.screen {
    case .recording, .notSaving:
      button("Pause", systemImage: "pause.fill") { await model.pause() }
      button("Stop", systemImage: "stop.fill", tint: Palette.live) { await model.stop() }
    case .paused, .interrupted:
      // Stop stays where it was: a second tap on Pause resumes.
      button("Resume", systemImage: "play.fill") { await model.resume() }
      button("Stop", systemImage: "stop.fill") { await model.stop() }
    case .stopped:
      Button("Undo") { Task { await model.undo() } }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.bordered)
        .frame(minHeight: 44)
        .padding(.trailing, Spacing.xs)
    case .ready:
      EmptyView()
    }
  }

  private func button(
    _ title: LocalizedStringKey, systemImage: String, tint: Color = .primary,
    action: @escaping () async -> Void
  ) -> some View {
    Button {
      Task { await action() }
    } label: {
      Label(title, systemImage: systemImage)
        .labelStyle(.iconOnly)
        .font(.title3)
        .foregroundStyle(tint)
        .frame(width: 44, height: 44)
        .contentShape(.rect)
    }
    .buttonStyle(.plain)
    .accessibilityShowsLargeContentViewer()
  }
}
