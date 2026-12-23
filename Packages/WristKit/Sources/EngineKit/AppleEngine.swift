import Foundation
import FoundationModels
import NoteKit

/// The Engine that runs on Apple's models (ADR-0001), for either stage
/// (ADR-0004): every Segment is transcribed on the device, and Foundation
/// Models writes the Note by guided generation. A transcript too long for one session is split into
/// windows of whole Segments; each window gives its Items and Mark
/// summaries, and more requests write the title, one-liner and mode from
/// the windows', a round of them at a time until one is left (TN3193: "split
/// the task into smaller steps, run each step with a new language model
/// session, and then assemble the results"). A request whose answer outgrows
/// the context anyway runs again on each half of its Segments. Nothing leaves
/// the device and nothing is billed.
public struct AppleEngine: Transcriber, NoteWriter {
  /// The tokens a request keeps free for what the model generates: the most a
  /// Note answer holds (`AppleSchema.maxItems` Items and `maxFlags` Flags):
  /// measured at about 55 tokens an Item before to-dos had a title, details,
  /// urgency and a time of day, which add about as much again (estimated).
  static let answerReserve = 1_500
  /// The most Segments transcribed at once.
  static let maxConcurrentTranscriptions = 2

  private let transcriber: any AppleTranscriber
  private let model: any AppleLanguageModel
  private let spokenLanguage: SpokenLanguage

  public var name: EngineName { .apple }

  /// The on-device model writes every route; whether it can run is known
  /// only when it is asked.
  public func checkCanWrite(_ input: EngineInput) throws {}

  /// - Parameter spokenLanguage: what the Wearer speaks, from their
  ///   Transcription settings (`EngineSettings.spokenLanguage`).
  public init(
    transcriber: any AppleTranscriber = SpeechAnalyzerTranscriber(),
    model: any AppleLanguageModel = OnDeviceLanguageModel(),
    spokenLanguage: SpokenLanguage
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
        let answers = try await asking(window) { segments in
          // A window's message names only the Marks with speech in it.
          let reply = try await model.respond(
            instructions: instructions,
            prompt: NoteSchema.userMessage(segments: segments, input: input),
            schema: AppleSchema.Note.generationSchema)
          return (
            try AppleSchema.decode(reply.content, as: NoteSchema.Note.self)
              .draft(segments: segments), Self.usage(reply.tokens)
          )
        }
        for (draft, used) in answers {
          usage = usage.adding(used)
          parts.append(draft)
        }
      }
      guard !parts.isEmpty else { throw EngineError.malformedResponse }
      let overview = try await overview(
        of: parts.map { PartOverview(title: $0.title, oneLiner: $0.oneLiner, mode: $0.mode) },
        input: input, usage: &usage)
      return EngineResult(
        draft: NoteDraft(
          title: overview.title, oneLiner: overview.oneLiner, mode: overview.mode,
          items: Self.grounded(parts.flatMap(\.items), in: transcript),
          segments: transcript, flags: parts.flatMap(\.flags)),
        usage: usage)
    }
  }

  /// The `items` whose quote was said in `transcript`, each due when that
  /// sentence, or the Item's own, says. With little said, the on-device model
  /// writes Items nobody spoke, and words to go with them (#123).
  private static func grounded(_ items: [DraftItem], in transcript: [Segment]) -> [DraftItem] {
    let said = transcript.map(\.text).joined(separator: " ")
    return items.filter { NoteSchema.wasSaid($0.quote, in: said) }.map { item in
      guard item.kind.isToDo || item.kind == .followUp else { return item }
      let due =
        NoteSchema.sentence(saying: item.quote, in: transcript).flatMap(SpokenDue.init(in:))
        ?? SpokenDue(in: item.text)
      var item = item
      item.due = due?.date
      item.dueTime = due?.time
      return item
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
      search: for window in windows {
        let answers = try await asking(window) { segments in
          let reply = try await model.respond(
            instructions: instructions,
            prompt: AnswerSchema.userMessage(input.with(segments: segments)),
            schema: AppleSchema.Answer.generationSchema)
          return (
            try AppleSchema.decode(reply.content, as: AnswerSchema.Answer.self).draft,
            Self.usage(reply.tokens)
          )
        }
        for (answer, used) in answers {
          usage = usage.adding(used)
          draft = answer
          if draft.isInTranscript { break search }
        }
      }
      return AnswerResult(draft: draft, usage: usage)
    }
  }

  // MARK: - Transcription

  /// Transcribes every Segment on the device in the Wearer's spoken
  /// language: the Note language says what a Note is written in, never what
  /// was said (ADR-0010). Nothing is billed.
  public func transcribe(_ input: EngineInput) async throws -> Transcription {
    let language = spokenLanguage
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

  /// What `ask` gives for `segments`; or, when its request outgrows the
  /// context (a model that does not stop generating fills it with the answer),
  /// what it gives for each half of `segments`, in order. A single Segment
  /// that outgrows it fails.
  private func asking<Answer>(
    _ segments: [Segment], _ ask: ([Segment]) async throws -> Answer
  ) async throws -> [Answer] {
    do {
      return [try await ask(segments)]
    } catch let error as LanguageModelError {
      guard case .contextSizeExceeded = error, segments.count > 1 else { throw error }
      let middle = segments.count / 2
      return try await asking(Array(segments[..<middle]), ask)
        + asking(Array(segments[middle...]), ask)
    }
  }

  // MARK: - Overview

  /// The title, one-liner and mode of one part of a Recording, or of several.
  private struct PartOverview {
    let title: String
    let oneLiner: String
    let mode: Mode
  }

  /// The title, one-liner and mode of the whole Recording, written from its
  /// parts'. A single part is its own overview. Parts that do not fit one
  /// request are written in groups that do, and the groups' overviews are
  /// written the same way, until one is left.
  private func overview(
    of parts: [PartOverview], input: EngineInput, usage: inout Usage
  ) async throws -> PartOverview {
    let instructions = try Prompt.appleNoteMerge.text()
    let schema = AppleSchema.Overview.generationSchema
    let budget =
      try await model.contextSize() - Self.answerReserve
      - model.tokenCount(of: instructions) - model.tokenCount(of: schema)
    func fits(_ group: [PartOverview]) async throws -> Bool {
      try await model.tokenCount(of: Self.mergeMessage(group, input: input)) <= budget
    }
    func merged(_ group: [PartOverview]) async throws -> PartOverview {
      let reply = try await model.respond(
        instructions: instructions, prompt: Self.mergeMessage(group, input: input),
        schema: schema)
      usage = usage.adding(Self.usage(reply.tokens))
      let overview = try AppleSchema.decode(reply.content, as: AppleSchema.DecodedOverview.self)
      return PartOverview(title: overview.title, oneLiner: overview.oneLiner, mode: overview.mode)
    }
    var parts = parts
    while parts.count > 1 {
      var round: [PartOverview] = []
      var group: [PartOverview] = []
      for part in parts {
        if try await fits(group + [part]) {
          group.append(part)
          continue
        }
        guard group.count > 1 else { throw EngineError.incomplete(reason: "context") }
        round.append(try await merged(group))
        group = [part]
      }
      round.append(group.count > 1 ? try await merged(group) : group[0])
      parts = round
    }
    guard let overview = parts.first else { throw EngineError.malformedResponse }
    return overview
  }

  /// What a merge request reads: each part's title, one-liner and mode, in
  /// order, under the Recording's own context.
  private static func mergeMessage(_ parts: [PartOverview], input: EngineInput) -> String {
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
