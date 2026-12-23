import Foundation
import NoteKit
import os

/// An Engine made of a transcription plan and a writing plan (ADR-0004), and
/// what writes a Template's sections, or why nothing may (ADR-0012).
/// Each plan lists the stages to try in order: a stage runs only when the
/// one before it failed for this Recording, so with Automatic writing the
/// Apple stage runs first and OpenAI takes over when it cannot. The last stage's error is
/// the pipeline's, which keeps the Recording and tries again. A transcript
/// without words is given to no writing stage: a model asked to write from
/// nothing makes something up (#123).
public struct StagedEngine: Engine {
  public let transcription: [any Transcriber]
  public let writing: [any NoteWriter]
  public let sections: Result<any SectionsWriter, SectionsBlock>
  private let log = Logger(category: "engine")

  /// - Precondition: neither plan is empty. `EngineSelection` makes no
  ///   Engine while a stage has nothing to run on.
  public init(
    transcription: [any Transcriber], writing: [any NoteWriter],
    sections: Result<any SectionsWriter, SectionsBlock>
  ) {
    precondition(!transcription.isEmpty && !writing.isEmpty, "a stage with no plan")
    self.transcription = transcription
    self.writing = writing
    self.sections = sections
  }

  /// Every stage on one Engine.
  public init(_ engine: some Transcriber & NoteWriter & SectionsWriter) {
    self.init(transcription: [engine], writing: [engine], sections: .success(engine))
  }

  public func makeNote(from input: EngineInput) async throws -> EngineResult {
    // A Note no writing stage can write is not transcribed.
    var writers: [any NoteWriter] = []
    var cannotWrite: (any Error)?
    for writer in writing {
      do {
        try writer.checkCanWrite(input)
        writers.append(writer)
      } catch {
        cannotWrite = error
      }
    }
    if writers.isEmpty, let cannotWrite { throw cannotWrite }
    let (transcribed, transcriber) = try await firstToRun(transcription, input.noteID) {
      try await $0.transcribe(input)
    }
    let written = try await write(transcribed.segments, input: input, with: writers)
    return EngineResult(
      draft: written.draft, usage: transcribed.usage.adding(written.usage),
      stages: NoteStages(transcription: transcriber.name, writing: written.stages?.writing))
  }

  public func extractNote(from transcript: [Segment], input: EngineInput) async throws
    -> EngineResult
  {
    try await write(transcript, input: input, with: writing)
  }

  /// The Note the first of `writers` that runs makes of `transcript`; an
  /// empty one, and no call, when it holds no words.
  private func write(_ transcript: [Segment], input: EngineInput, with writers: [any NoteWriter])
    async throws -> EngineResult
  {
    guard transcript.hasWords else {
      return EngineResult(
        draft: NoteDraft(
          title: "", oneLiner: "", mode: input.mode, items: [], segments: transcript),
        usage: .none, stages: NoteStages(transcription: nil, writing: nil))
    }
    let (written, writer) = try await firstToRun(writers, input.noteID) {
      try await $0.extractNote(from: transcript, input: input)
    }
    return EngineResult(
      draft: written.draft, usage: written.usage,
      stages: NoteStages(transcription: nil, writing: writer.name))
  }

  public func writeSections(_ input: SectionsInput) async throws -> SectionsResult {
    let writer = try sections.get()
    let written = try await writer.writeSections(input)
    return SectionsResult(sections: written.sections, usage: written.usage, writing: writer.name)
  }

  public func answer(_ input: QuestionInput) async throws -> AnswerResult {
    try await firstToRun(writing, input.noteID) { try await $0.answer(input) }.0
  }

  /// The result of the first stage in `plan` that runs, and that stage. A
  /// stage that fails for any reason hands over to the next, unless the
  /// Note's task itself was cancelled.
  private func firstToRun<Stage: Sendable, Result: Sendable>(
    _ plan: [Stage], _ noteID: UUID, _ run: (Stage) async throws -> Result
  ) async throws -> (Result, Stage) {
    for (index, stage) in plan.enumerated() {
      do {
        return (try await run(stage), stage)
      } catch  where index < plan.count - 1 && !Task.isCancelled {
        // Any error, a cancellation the stage raised of its own included:
        // only a Note whose own task was cancelled stops here.
        log.info(
          "Note \(noteID, privacy: .public): stage \(index) failed (\(String(describing: type(of: error)), privacy: .public)), trying the next"
        )
      }
    }
    preconditionFailure("a stage with no plan")
  }
}
