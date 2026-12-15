#if DEBUG
  import AVFAudio
  import Foundation
  import NoteKit
  import TransferKit

  /// The simulator cannot run `transferUserInfo` or `transferFile`, so
  /// launching with `-askFixture` answers every question on the Watch itself,
  /// after a second, with an answer citing two Segments and their clips:
  /// `xcrun simctl launch <device> com.canhta.wristnote.watchkitapp -seedFixtureNotes -askFixture`.
  /// `-askQuestion "text"` stands in for dictation, which the simulator lacks;
  /// `-askFixtureOutcome notInTranscript|offline` picks another outcome.
  enum FixtureQuestion {
    static var isAsked: Bool { ProcessInfo.processInfo.arguments.contains("-askFixture") }

    /// The question launch arguments stand in for dictating.
    static var dictatedQuestion: String? { UserDefaults.standard.string(forKey: "askQuestion") }

    @MainActor static func installIfAsked(into questions: QuestionModel) {
      guard isAsked else { return }
      questions.sendQuestion = { question in
        Task { @MainActor in
          try? await Task.sleep(for: .seconds(1))
          let evidence = [
            EvidenceSegment(segmentID: 0, startMilliseconds: 22_000, durationMilliseconds: 2_000),
            EvidenceSegment(segmentID: 1, startMilliseconds: 42_000, durationMilliseconds: 2_000),
          ]
          let outcome: QuestionOutcome
          switch UserDefaults.standard.string(forKey: "askFixtureOutcome") {
          case "notInTranscript":
            outcome = .answered(
              Answer(text: Answer.notInTranscriptText(), isFromTranscript: false, evidence: []))
          case "offline":
            outcome = .failed(.offline)
          default:
            outcome = .answered(
              Answer(
                text: FixtureLanguage.pick(
                  "Minh asked for the Q1 budget numbers by Thursday.",
                  "Minh xin số liệu ngân sách quý một trước thứ Năm."),
                isFromTranscript: true, evidence: evidence))
            for segment in evidence {
              if let file = try? writeTone(), let clips = Optional(questions.clips) {
                try? clips.save(
                  moving: file,
                  as: AnswerClipMetadata(
                    questionID: question.questionID, segmentID: segment.segmentID))
                questions.clipArrived(
                  AnswerClipMetadata(
                    questionID: question.questionID, segmentID: segment.segmentID))
              }
            }
          }
          questions.replyArrived(
            QuestionReply(
              questionID: question.questionID, noteID: question.noteID, outcome: outcome))
        }
        return true
      }
    }

    private static func writeTone() throws -> URL {
      let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
      let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16_000, AVNumberOfChannelsKey: 1,
      ]
      let file = try AVAudioFile(forWriting: url, settings: settings)
      let format = file.processingFormat
      let frames = AVAudioFrameCount(format.sampleRate * 4)
      guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
        let samples = buffer.floatChannelData?[0]
      else { throw CocoaError(.fileWriteUnknown) }
      buffer.frameLength = frames
      for frame in 0..<Int(frames) {
        samples[frame] = Float(sin(2 * Double.pi * 440 * Double(frame) / format.sampleRate)) * 0.2
      }
      try file.write(from: buffer)
      return url
    }
  }
#endif
