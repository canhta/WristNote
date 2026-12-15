import NoteKit
import SwiftUI

/// The Ask button on a Note's Actions page: dictate a question, then read the answer.
struct AskButton: View {
  let noteID: UUID
  @Environment(QuestionModel.self) private var questions
  @State private var showsAnswer = false

  var body: some View {
    Button("Ask", systemImage: "mic.fill") {
      Task {
        guard let question = await Dictation.text() else { return }
        questions.ask(noteID: noteID, text: question)
        showsAnswer = true
      }
    }
    .navigationDestination(isPresented: $showsAnswer) { AnswerView() }
  }
}

/// The answer to the latest question, with its Evidence Segments to replay.
struct AnswerView: View {
  @Environment(QuestionModel.self) private var questions
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 8) {
        switch questions.state {
        case .idle:
          Text("Ask a question about this Note.")
        case .waiting(let question):
          Question(text: question)
          WaitingView()
          Button("Cancel", role: .cancel) {
            questions.cancel()
            dismiss()
          }
        case .answered(let question, let answer):
          Question(text: question)
          Text(answer.text)
            .fixedSize(horizontal: false, vertical: true)
          if !answer.evidence.isEmpty {
            EvidenceList(evidence: answer.evidence)
          }
        case .failed(let question, let failure):
          Question(text: question)
          Text(failure.wristText)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .hiddenInAlwaysOn()
    }
    .navigationTitle("Ask")
  }
}

private struct Question: View {
  let text: String

  var body: some View {
    Text(text)
      .font(.footnote)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// "Asking your iPhone…", and a hint if the answer takes long.
private struct WaitingView: View {
  @State private var isSlow = false

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: 6) {
        ProgressView()
        Text("Asking your iPhone…")
      }
      if isSlow {
        Text("Keep your iPhone nearby. The answer arrives when it can.")
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
    .task {
      try? await Task.sleep(for: .seconds(15))
      isSlow = true
    }
  }
}

/// One row per Evidence Segment; a tap plays it.
private struct EvidenceList: View {
  let evidence: [EvidenceSegment]
  @Environment(QuestionModel.self) private var questions
  @Environment(EvidencePlayer.self) private var player
  @Environment(RecordingModel.self) private var recording

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text("Evidence")
        .font(.footnote)
        .foregroundStyle(.secondary)
      ForEach(evidence) { segment in
        let clip = questions.clip(segmentID: segment.segmentID)
        let isPlaying = clip != nil && player.playing == clip
        Button {
          guard let clip else { return }
          Task { await player.toggle(clip, isRecordingOpen: recording.screen.isRecordingOpen) }
        } label: {
          Label(segment.label, systemImage: isPlaying ? "stop.fill" : "play.fill")
        }
        .accessibilityLabel(
          isPlaying ? "Stop evidence from \(segment.label)" : "Play evidence from \(segment.label)"
        )
        .disabled(clip == nil)
      }
      if let problem = player.problem {
        Text(problem)
          .font(.footnote)
          .foregroundStyle(.secondary)
      }
    }
  }
}

extension EvidenceSegment {
  /// Where in the Recording the Segment starts, such as "0:42".
  fileprivate var label: String {
    let seconds = startMilliseconds / 1000
    return "\(seconds / 60):" + String(format: "%02d", seconds % 60)
  }
}

extension QuestionFailure {
  /// What the Wearer reads on the wrist when a question got no answer.
  var wristText: String {
    switch self {
    case .noteNotReady: "Your iPhone doesn't have this Note ready yet."
    case .noEngine: "Set up an Engine in WristNote on your iPhone to ask questions."
    case .offline: "Your iPhone couldn't reach the Engine. Try again when it is online."
    case .failed: "Couldn't get an answer. Try again."
    }
  }
}
