import DesignKit
import Foundation
import NoteKit
import SwiftUI
import TransferKit

/// The Ask button on a Note's Actions page: dictate a question, then read the answer.
struct AskButton: View {
  let noteID: UUID
  @Environment(WatchQuestions.self) private var questions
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
  @Environment(WatchQuestions.self) private var questions
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Spacing.s) {
        switch questions.state {
        case .idle:
          Text("Ask about this Note.")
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
          ProblemLabel(failure.wristText)
          Button("Try Again") { questions.askAgain() }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .scenePadding(.horizontal)
      .hiddenInAlwaysOn()
    }
    .navigationTitle("Ask")
  }
}

/// The Wearer's question, set apart from the answer as a quote.
private struct Question: View {
  let text: String

  var body: some View {
    Label {
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "quote.opening")
        .foregroundStyle(Palette.accent)
    }
    .font(.footnote)
    .foregroundStyle(.secondary)
  }
}

/// "Asking iPhone…", and a hint if the answer takes long.
private struct WaitingView: View {
  @State private var isSlow = false

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      HStack(spacing: Spacing.s) {
        ProgressView()
          .tint(Palette.accent)
        Text("Asking iPhone…")
      }
      if isSlow {
        Text("Keep your iPhone nearby.")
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
  @Environment(WatchQuestions.self) private var questions
  @Environment(EvidencePlayer.self) private var player

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      Text("Evidence")
        .font(.footnote)
        .foregroundStyle(.secondary)
      ForEach(evidence) { segment in
        let clip = questions.clip(segmentID: segment.segmentID)
        EvidenceButton(
          startMilliseconds: segment.startMilliseconds,
          isPlaying: clip != nil && player.playing == clip
        ) {
          guard let clip else { return }
          Task { await player.toggle(clip) }
        }
        .disabled(clip == nil)
      }
      if let problem = player.problem {
        ProblemLabel(problem)
          .font(.footnote)
      }
    }
  }
}

extension QuestionFailure {
  /// What the Wearer reads on the wrist when a question got no answer.
  var wristText: LocalizedStringResource {
    switch self {
    case .noteNotReady: LocalizedStringResource("This Note isn’t ready yet.")
    case .keyNeeded: LocalizedStringResource("Add your OpenAI key on iPhone.")
    case .agreementNeeded: LocalizedStringResource("On iPhone, review what’s sent to OpenAI.")
    case .keyUnreadable: LocalizedStringResource("iPhone couldn’t read your OpenAI key.")
    case .appleIntelligenceUnavailable:
      LocalizedStringResource("Apple Intelligence can’t answer now.")
    case .transcriptionUnavailable:
      LocalizedStringResource("Your iPhone can’t transcribe. Check Settings there.")
    case .writingIsOff:
      LocalizedStringResource("To ask, change Writing in Settings on iPhone.")
    case .offline:
      LocalizedStringResource("Couldn’t reach OpenAI.")
    case .failed: LocalizedStringResource("No answer.")
    }
  }
}
