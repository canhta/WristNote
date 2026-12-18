import Foundation
import FoundationModels
import NoteKit

/// The Engine that runs on Apple's models (ADR-0001), for either stage
/// (ADR-0004): every Segment is transcribed on the device, and Foundation
/// Models writes the Note by guided generation. A transcript too long for one session is split into
/// windows of whole Segments; each window gives its Items and Mark
/// summaries, and one more request writes the title, one-liner and mode from
/// the windows' (TN3193: "split the task into smaller steps, run each step
/// with a new language model session, and then assemble the results").
/// Nothing leaves the device and nothing is billed.
public struct AppleEngine: Transcriber, NoteWriter {
  /// The tokens a request keeps free for what the model generates.
  static let answerReserve = 1_000
  /// The most Segments transcribed at once.
  static let maxConcurrentTranscriptions = 2

  private let transcriber: any AppleTranscriber
  private let model: any AppleLanguageModel
  private let spokenLanguage: SpokenLanguage

  public var name: EngineName { .apple }

  /// The on-device model writes every route; whether it can run is known
  /// only when it is asked.
  public func checkCanWrite(_ input: EngineInput) throws {}

  /// The Apple Engine writes no sections yet (#96): a Note it writes keeps
  /// its Template's snapshot and has no sections, and nothing is asked of
  /// the model.
  public func writeSections(_ input: SectionsInput) async throws -> SectionsResult { .none }

  /// - Parameter spokenLanguage: what the Wearer speaks when their Note
  ///   language is automatic; their chosen Note language wins otherwise.
  public init(
    transcriber: any AppleTranscriber = SpeechAnalyzerTranscriber(),
    model: any AppleLanguageModel = OnDeviceLanguageModel(),
    spokenLanguage: SpokenLanguage = .preferred()
  ) {
    self.transcriber = transcriber
    self.model = model
    self.spokenLanguage = spokenLanguage
  }

  public func extractNote(
    from transcript: [Segment], input: EngineInput
  ) async throws -> EngineResult {
    try await mapped {
      let instructions = try Prompt.appleNoteExtraction.text()
      let windows = try await self.windows(
        of: transcript, instructions: instructions, schema: AppleSchema.Note.generationSchema,
        message: { NoteSchema.userMessage(segments: $0, input: input) })
      var usage = Usage.none
      var parts: [NoteDraft] = []
      for window in windows {
        // A window's message names only the Marks with speech in it.
        let reply = try await model.respond(
          instructions: instructions,
          prompt: NoteSchema.userMessage(segments: window, input: input),
          schema: AppleSchema.Note.generationSchema)
        usage = usage.adding(Self.usage(reply.tokens))
        parts.append(
          try AppleSchema.decode(reply.content, as: NoteSchema.Note.self).draft(segments: window))
      }
      guard let first = parts.first else { throw EngineError.malformedResponse }
      var overview = (title: first.title, oneLiner: first.oneLiner, mode: first.mode)
      if parts.count > 1 {
        let reply = try await model.respond(
          instructions: try Prompt.appleNoteMerge.text(),
          prompt: Self.mergeMessage(parts, input: input),
          schema: AppleSchema.Overview.generationSchema)
        usage = usage.adding(Self.usage(reply.tokens))
        let merged = try AppleSchema.decode(reply.content, as: AppleSchema.DecodedOverview.self)
        overview = (merged.title, merged.oneLiner, merged.mode)
      }
      return EngineResult(
        draft: NoteDraft(
          title: overview.title, oneLiner: overview.oneLiner, mode: overview.mode,
          items: parts.flatMap(\.items), segments: transcript, flags: parts.flatMap(\.flags)),
        usage: usage)
    }
  }

  public func answer(_ input: QuestionInput) async throws -> AnswerResult {
    try await mapped {
      let instructions = try Prompt.answer.text()
      let windows = try await self.windows(
        of: input.segments, instructions: instructions,
        schema: AppleSchema.Answer.generationSchema,
        message: { AnswerSchema.userMessage(input.with(segments: $0)) })
      var usage = Usage.none
      var draft = AnswerDraft(text: "", isInTranscript: false, segmentIDs: [])
      // The first window that holds the answer gives it; when none does, the
      // last one says it is not there.
      for window in windows {
        let reply = try await model.respond(
          instructions: instructions,
          prompt: AnswerSchema.userMessage(input.with(segments: window)),
          schema: AppleSchema.Answer.generationSchema)
        usage = usage.adding(Self.usage(reply.tokens))
        draft = try AppleSchema.decode(reply.content, as: AnswerSchema.Answer.self).draft
        if draft.isInTranscript { break }
      }
      return AnswerResult(draft: draft, usage: usage)
    }
  }

  // MARK: - Transcription

  /// Transcribes every Segment on the device, in the Note language when the
  /// Wearer chose one, else in their spoken language. Nothing is billed.
  public func transcribe(_ input: EngineInput) async throws -> Transcription {
    let language: SpokenLanguage =
      switch input.noteLanguage {
      case .english: .english
      case .vietnamese: .vietnamese
      case .automatic: spokenLanguage
      }
    let vocabulary = TranscriptionKeywords.sanitised(input.vocabulary)
    let texts = try await withThrowingTaskGroup(of: [(Int, String)].self) { group in
      for run in OpenAIEngine.runs(of: input.segments, count: Self.maxConcurrentTranscriptions) {
        group.addTask {
          var texts: [(Int, String)] = []
          for segment in run {
            texts.append(
              (
                segment.id,
                try await transcriber.transcribe(
                  segment.audio, in: language, vocabulary: vocabulary)
              ))
          }
          return texts
        }
      }
      var texts: [Int: String] = [:]
      for try await run in group {
        for (id, text) in run { texts[id] = text }
      }
      return texts
    }
    return Transcription(
      segments: input.segments.map { segment in
        Segment(
          id: segment.id, startMilliseconds: segment.startMilliseconds,
          durationMilliseconds: segment.durationMilliseconds, text: texts[segment.id] ?? "")
      },
      usage: .none)
  }

  // MARK: - Windows

  /// `segments` cut, in order, into runs whose `message` fits one request
  /// together with the instructions, the schema and the room the model needs
  /// to answer. Always at least one window.
  private func windows(
    of segments: [Segment], instructions: String, schema: GenerationSchema,
    message: ([Segment]) -> String
  ) async throws -> [[Segment]] {
    let budget =
      try await model.contextSize() - Self.answerReserve
      - model.tokenCount(of: instructions) - model.tokenCount(of: schema)
    func fits(_ window: [Segment]) async throws -> Bool {
      try await model.tokenCount(of: message(window)) <= budget
    }
    var windows: [[Segment]] = []
    var window: [Segment] = []
    for segment in segments {
      if try await fits(window + [segment]) {
        window.append(segment)
        continue
      }
      guard !window.isEmpty, try await fits([segment]) else {
        throw EngineError.incomplete(reason: "context")
      }
      windows.append(window)
      window = [segment]
    }
    windows.append(window)
    return windows
  }

  /// What the merge request reads: each window's title, one-liner and mode,
  /// in order, under the Recording's own context.
  private static func mergeMessage(_ parts: [NoteDraft], input: EngineInput) -> String {
    let header = NoteSchema.userMessage(segments: [], input: input)
      .replacingOccurrences(of: "\nTranscript Segments:\n", with: "")
    let lines = parts.enumerated().map { index, part in
      "Part \(index + 1) (\(part.mode.rawValue)): \(part.title). \(part.oneLiner)"
    }
    return header + "\n\nParts of the Recording, in order:\n" + lines.joined(separator: "\n")
  }

  // MARK: - Usage and errors

  /// On-device tokens, priced at nothing; no audio is billed.
  private static func usage(_ tokens: TokenUsage) -> Usage {
    Usage(audioSeconds: 0, tokensByModel: [ModelConfiguration.appleOnDevice.id: tokens])
  }

  /// Runs `work`, turning Foundation Models errors into `EngineError`s.
  private func mapped<Value>(_ work: () async throws -> Value) async throws -> Value {
    do {
      return try await work()
    } catch let error as LanguageModelError {
      throw Self.engineError(error)
    } catch is SystemLanguageModel.Error {
      throw EngineError.modelUnavailable
    } catch is GeneratedContent.ParsingError {
      throw EngineError.malformedResponse
    }
  }

  static func engineError(_ error: LanguageModelError) -> EngineError {
    switch error {
    case .rateLimited: .rateLimited
    case .refusal, .guardrailViolation: .refused
    case .unsupportedLanguageOrLocale: .unsupportedLanguage
    case .contextSizeExceeded: .incomplete(reason: "context")
    case .timeout: .modelUnavailable
    default: .malformedResponse
    }
  }
}

extension QuestionInput {
  /// The same question about only `segments` of the transcript.
  func with(segments: [Segment]) -> QuestionInput {
    QuestionInput(
      noteID: noteID, question: question, segments: segments, recordedAt: recordedAt,
      timeZone: timeZone)
  }
}
