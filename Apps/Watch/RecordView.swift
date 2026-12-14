import SwiftUI
import TransferKit

/// The Watch's main screen: a large Record button, then a timer with a
/// recording indicator and Stop, then a 3-second Undo.
struct RecordView: View {
  @Environment(RecordingModel.self) private var model

  var body: some View {
    VStack(spacing: 8) {
      switch model.screen {
      case .ready:
        ReadyView { Task { await model.start() } }
      case .recording(let startedAt):
        RecordingView(startedAt: startedAt) { Task { await model.stop() } }
      case .stopped(_, let undoUntil):
        StoppedView(undoUntil: undoUntil) { Task { await model.undo() } }
      }
      if let sync = model.sync {
        SyncStatusView(progress: sync)
      }
      if let problem = model.problem {
        Text(problem)
          .font(.footnote)
          .foregroundStyle(.secondary)
          .multilineTextAlignment(.center)
      }
    }
  }
}

/// "Syncing x/y" while the latest Recording's Chunks travel to the iPhone.
private struct SyncStatusView: View {
  let progress: SyncProgress

  var body: some View {
    Group {
      if progress.isComplete {
        Label("Sent to iPhone", systemImage: "checkmark")
      } else {
        Text("Syncing \(progress.deliveredChunks)/\(progress.sentChunks)")
          .monospacedDigit()
      }
    }
    .font(.footnote)
    .foregroundStyle(.secondary)
  }
}

private struct ReadyView: View {
  let record: () -> Void

  var body: some View {
    Button(action: record) {
      Image(systemName: "mic.fill")
        .font(.system(size: 44))
        .frame(width: 120, height: 120)
    }
    .buttonStyle(.borderedProminent)
    .buttonBorderShape(.circle)
    .tint(.red)
    .accessibilityLabel("Record")
  }
}

private struct RecordingView: View {
  let startedAt: Date
  let stop: () -> Void

  var body: some View {
    HStack(spacing: 6) {
      Circle()
        .fill(.red)
        .frame(width: 10, height: 10)
        .accessibilityHidden(true)
      Text(timerInterval: startedAt...Date.distantFuture, countsDown: false)
        .font(.title2.monospacedDigit())
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Recording")
    Button(action: stop) {
      Label("Stop", systemImage: "stop.fill")
    }
    .tint(.red)
  }
}

private struct StoppedView: View {
  let undoUntil: Date
  let undo: () -> Void

  var body: some View {
    Text("Stopped")
      .font(.headline)
    Button(action: undo) {
      Label("Undo", systemImage: "arrow.uturn.backward")
    }
    Text(timerInterval: Date.now...undoUntil, countsDown: true)
      .font(.footnote.monospacedDigit())
      .foregroundStyle(.secondary)
  }
}

#Preview {
  RecordView()
    .environment(RecordingModel { _ in })
}
