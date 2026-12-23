#if DEBUG
  import AVFAudio
  import Foundation
  import NoteKit
  import TransferKit

  /// The simulator cannot run `transferUserInfo` or `transferFile`, so
  /// launching with `-askFixture` answers every question on the Watch itself,
  /// after a second, with an answer citing two Segments and their clips. Both
  /// come in through the Watch's link, as the iPhone's do:
  /// `xcrun simctl launch <device> com.canhta.wristnote.watchkitapp -seedFixtureNotes -askFixture`.
  /// `-askQuestion "text"` stands in for dictation, which the simulator lacks;
  /// `-askFixtureOutcome notInTranscript`, or a `QuestionFailure`'s name,
  /// picks another outcome.
  enum FixtureQuestion {
    static var isAsked: Bool { ProcessInfo.processInfo.arguments.contains("-askFixture") }

    /// The question launch arguments stand in for dictating.
    static var dictatedQuestion: String? { UserDefaults.standard.string(forKey: "askQuestion") }

    /// Takes the Watch's requests in place of WCSession when asked for.
    static let session: Session? = isAsked ? Session() : nil

    static func answerIfAsked(through link: WatchChunkLink) {
      guard let session else { return }
      Task {
        for await question in session.questions {
          try? await Task.sleep(for: .seconds(1))
          answer(question, through: link)
        }
      }
    }

    private static func answer(_ question: Question, through link: WatchChunkLink) {
      let evidence = [
        EvidenceSegment(segmentID: 0, startMilliseconds: 22_000, durationMilliseconds: 2_000),
        EvidenceSegment(segmentID: 1, startMilliseconds: 42_000, durationMilliseconds: 2_000),
      ]
      let outcome: QuestionOutcome
      let asked = UserDefaults.standard.string(forKey: "askFixtureOutcome")
      if let failure = asked.flatMap(QuestionFailure.init) {
        outcome = .failed(failure)
      } else if asked == "notInTranscript" {
        outcome = .answered(
          Answer(text: Answer.notInTranscriptText(), isFromTranscript: false, evidence: []))
      } else {
        outcome = .answered(
          Answer(
            text: FixtureLanguage.pick(
              "Minh asked for the Q1 budget numbers by Thursday.",
              "Minh xin số liệu ngân sách quý một trước thứ Năm."),
            isFromTranscript: true, evidence: evidence))
        for segment in evidence {
          guard let file = try? writeTone() else { continue }
          let clip = AnswerClipMetadata(
            questionID: question.questionID, segmentID: segment.segmentID)
          link.receive(file: file, metadata: clip.transferMetadata)
        }
      }
      link.receive(
        userInfo: QuestionReply(
          questionID: question.questionID, noteID: question.noteID, outcome: outcome
        ).userInfo)
    }

    /// Hands questions to the fixture, and everything else to WCSession.
    struct Session: UserInfoSession {
      let questions: AsyncStream<Question>
      private let asked: AsyncStream<Question>.Continuation
      private let iPhone = DefaultUserInfoSession()

      init() {
        (questions, asked) = AsyncStream.makeStream(of: Question.self)
      }

      var isActivated: Bool { true }

      func transferUserInfo(_ userInfo: [String: Any]) {
        if let question = Question(userInfo: userInfo) {
          asked.yield(question)
        } else if iPhone.isActivated {
          iPhone.transferUserInfo(userInfo)
        }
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
