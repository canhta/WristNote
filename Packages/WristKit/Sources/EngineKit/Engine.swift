import Foundation
import NoteKit

/// What the pipeline talks to (ADR-0004): audio and context in, a Note draft
/// out, with usage and where each stage ran. The app's one kind of Engine is
/// `StagedEngine`, a transcription stage and a writing stage chosen apart.
public protocol Engine: Sendable {
  func makeNote(from input: EngineInput) async throws -> EngineResult

  /// Writes the Note again from a transcript already in hand, without
  /// transcribing: re-writing a Note with another Template, and Eval's
  /// extraction-only scoring. `input.segments` may be empty; the transcript's
  /// times are the ones the draft's Evidence is on.
  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult

  /// The summary pass (ADR-0012): the sections `input.template` asks for,
  /// written from a Note already made. It never returns Items. Throws the
  /// `SectionsBlock` when nothing may write them.
  func writeSections(_ input: SectionsInput) async throws -> SectionsResult

  /// Answers a question about one Note from its transcript alone.
  func answer(_ input: QuestionInput) async throws -> AnswerResult
}

/// The transcription stage of an Engine: every Segment's audio in, its text
/// out, on the Engine's timeline.
public protocol Transcriber: Sendable {
  var name: EngineName { get }
  func transcribe(_ input: EngineInput) async throws -> Transcription
}

/// The writing stage of an Engine: a transcript in, the Note draft out; and
/// the answer to a question from a Note's transcript.
public protocol NoteWriter: Sendable {
  var name: EngineName { get }
  /// Throws when this stage cannot write the Note of `input` at all, so
  /// nothing is transcribed for a Note no stage can write.
  func checkCanWrite(_ input: EngineInput) throws
  /// The Note from `transcript`. `input.segments` may be empty; the
  /// transcript's times are the ones the draft's Evidence is on.
  func extractNote(from transcript: [Segment], input: EngineInput) async throws -> EngineResult
  func answer(_ input: QuestionInput) async throws -> AnswerResult
}

/// The summary pass of an Engine: the sections `input.template` asks for,
/// from a Note already made. OpenAI alone writes them (ADR-0012).
public protocol SectionsWriter: Sendable {
  var name: EngineName { get }
  func writeSections(_ input: SectionsInput) async throws -> SectionsResult
}

/// What a transcription stage returns: every Segment with the text heard in
/// it, in order, and what hearing it cost.
public struct Transcription: Hashable, Sendable {
  public let segments: [Segment]
  public let usage: Usage

  public init(segments: [Segment], usage: Usage) {
    self.segments = segments
    self.usage = usage
  }
}

/// What an Engine is given: the Recording's Segments and its context.
///
/// The Segments sit back to back on the Engine's timeline: the Recording with
/// its long silences removed. Every time an Engine returns (Segment starts,
/// Evidence timestamps) is on that timeline; the pipeline maps it back to the
/// original audio.
public struct EngineInput: Hashable, Sendable {
  public let noteID: UUID
  /// The Recording's speech, in order.
  public let segments: [SegmentAudio]
  /// The length of the original Recording.
  public let durationMilliseconds: Int
  public let mode: Mode
  public let recordedAt: Date
  public let timeZone: TimeZone
  /// The Wearer's name and role from their profile; empty when not given.
  public let wearerName: String
  public let wearerRole: String
  /// The language the Wearer chose for their Notes (ADR-0010).
  public let noteLanguage: NoteLanguage
  /// The title of the calendar event the Recording overlapped; empty when
  /// there was none. Context for extraction, never sent for transcription.
  public let eventTitle: String
  /// Names and terms the Wearer expects to hear, used as transcription hints
  /// (see `TranscriptionKeywords`).
  public let vocabulary: [String]
  /// The Wearer's Marks that have speech around them.
  public let marks: [MarkContext]

  public init(
    noteID: UUID,
    segments: [SegmentAudio],
    durationMilliseconds: Int,
    mode: Mode,
    recordedAt: Date,
    timeZone: TimeZone,
    wearerName: String = "",
    wearerRole: String = "",
    vocabulary: [String],
    marks: [MarkContext] = [],
    eventTitle: String = "",
    noteLanguage: NoteLanguage = .automatic
  ) {
    self.noteID = noteID
    self.segments = segments
    self.durationMilliseconds = durationMilliseconds
    self.mode = mode
    self.recordedAt = recordedAt
    self.timeZone = timeZone
    self.wearerName = wearerName
    self.wearerRole = wearerRole
    self.vocabulary = vocabulary
    self.marks = marks
    self.eventTitle = eventTitle
    self.noteLanguage = noteLanguage
  }
}

/// A Mark the Wearer placed, and the Segments spoken within
/// `FlaggedMark.windowMilliseconds` either side of it. The Engine summarises
/// what was said there; a Mark with nothing said around it is not given.
public struct MarkContext: Codable, Hashable, Sendable {
  /// Position among all the Recording's Marks, oldest first. A draft's flag
  /// names its Mark by this.
  public let index: Int
  /// Where the Mark is, in milliseconds from the start of the Recording.
  public let milliseconds: Int
  public let segmentIDs: [Int]

  public init(index: Int, milliseconds: Int, segmentIDs: [Int]) {
    self.index = index
    self.milliseconds = milliseconds
    self.segmentIDs = segmentIDs
  }

  /// The Mark with only the Segments of `transcript` that hold speech, or nil
  /// when none does: the Segmenter keeps noisy audio whole, so a Segment near
  /// a Mark can come back from transcription with no words, and a Mark with
  /// nothing said around it gets no flag.
  public func speaking(in transcript: [Segment]) -> MarkContext? {
    let spoken = Set(
      transcript.filter {
        !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      }.map(\.id))
    let heard = segmentIDs.filter(spoken.contains)
    return heard.isEmpty
      ? nil : MarkContext(index: index, milliseconds: milliseconds, segmentIDs: heard)
  }

  /// The words its Segments hold from a little before the Mark, which the
  /// Wearer places on hearing something, to just after it. The transcript has
  /// no word timings, so they are found in proportion to the Segment's text.
  func words(in transcript: [Segment]) -> String {
    let start = milliseconds - 6_000
    let end = milliseconds + 3_000
    return transcript.filter { segmentIDs.contains($0.id) && $0.durationMilliseconds > 0 }
      .flatMap { segment -> ArraySlice<Substring> in
        let words = segment.text.split(whereSeparator: \.isWhitespace)
        func index(at moment: Int) -> Double {
          let part = Double(moment - segment.startMilliseconds)
          return min(max(part / Double(segment.durationMilliseconds), 0), 1) * Double(words.count)
        }
        return words[Int(index(at: start))..<Int(index(at: end).rounded(.up))]
      }
      .joined(separator: " ")
  }
}

/// One Segment's audio as an Engine receives it.
public struct SegmentAudio: Hashable, Sendable, Identifiable {
  public let id: Int
  /// An AAC file holding just this Segment.
  public let audio: URL
  /// Where the Segment starts on the Engine's timeline.
  public let startMilliseconds: Int
  public let durationMilliseconds: Int
  /// Who speaks when in this Segment; empty when the Recording holds one voice
  /// or the voices could not be told apart.
  public let turns: [SpeakerTurn]

  public init(
    id: Int, audio: URL, startMilliseconds: Int, durationMilliseconds: Int,
    turns: [SpeakerTurn] = []
  ) {
    self.id = id
    self.audio = audio
    self.startMilliseconds = startMilliseconds
    self.durationMilliseconds = durationMilliseconds
    self.turns = turns
  }
}

/// What an Engine returns: a Note draft, what it cost, and where each stage
/// ran (`nil` from a stage on its own, which `StagedEngine` fills in).
public struct EngineResult: Hashable, Sendable {
  public let draft: NoteDraft
  public let usage: Usage
  public let stages: NoteStages?

  public init(draft: NoteDraft, usage: Usage, stages: NoteStages? = nil) {
    self.draft = draft
    self.usage = usage
    self.stages = stages
  }
}

/// The Engine's proposal for a Note, before the pipeline validates it.
public struct NoteDraft: Codable, Hashable, Sendable {
  public let title: String
  public let oneLiner: String
  /// The Engine's classification of the Recording.
  public let mode: Mode
  public let items: [DraftItem]
  /// Per-Segment transcript text; Items may cite only these Segments.
  /// Times are on the Engine's timeline (see `EngineInput`).
  public let segments: [Segment]
  /// A summary for each Mark in `EngineInput.marks`.
  public let flags: [DraftFlag]
  /// The sections the summary pass wrote for the Note's Template (ADR-0012):
  /// extraction never writes them, and they are empty for a Template that
  /// asks for nothing, Default above all.
  public let sections: [NoteSection]

  public init(
    title: String,
    oneLiner: String,
    mode: Mode,
    items: [DraftItem],
    segments: [Segment],
    flags: [DraftFlag] = [],
    sections: [NoteSection] = []
  ) {
    self.title = title
    self.oneLiner = oneLiner
    self.mode = mode
    self.items = items
    self.segments = segments
    self.flags = flags
    self.sections = sections
  }
}

extension NoteDraft {
  /// The same draft with `sections` in place of its own.
  public func with(sections: [NoteSection]) -> NoteDraft {
    NoteDraft(
      title: title, oneLiner: oneLiner, mode: mode, items: items, segments: segments, flags: flags,
      sections: sections)
  }
}

extension NoteDraft {
  private enum CodingKeys: String, CodingKey {
    case title, oneLiner, mode, items, segments, flags, sections
  }

  /// A draft without sections is stored without the key, as every draft
  /// written with Default is: an absent key reads as no sections.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      title: try container.decode(String.self, forKey: .title),
      oneLiner: try container.decode(String.self, forKey: .oneLiner),
      mode: try container.decode(Mode.self, forKey: .mode),
      items: try container.decode([DraftItem].self, forKey: .items),
      segments: try container.decode([Segment].self, forKey: .segments),
      flags: try container.decode([DraftFlag].self, forKey: .flags),
      sections: try container.decodeIfPresent([NoteSection].self, forKey: .sections) ?? [])
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(title, forKey: .title)
    try container.encode(oneLiner, forKey: .oneLiner)
    try container.encode(mode, forKey: .mode)
    try container.encode(items, forKey: .items)
    try container.encode(segments, forKey: .segments)
    try container.encode(flags, forKey: .flags)
    if !sections.isEmpty { try container.encode(sections, forKey: .sections) }
  }
}

/// What the Engine says was going on around one Mark.
public struct DraftFlag: Codable, Hashable, Sendable {
  /// The `MarkContext.index` of the Mark.
  public let markIndex: Int
  public let summary: String

  public init(markIndex: Int, summary: String) {
    self.markIndex = markIndex
    self.summary = summary
  }
}

/// A question about one Note and the transcript that may answer it.
public struct QuestionInput: Hashable, Sendable {
  public let noteID: UUID
  public let question: String
  /// The Note's transcript; an answer may cite only these Segments.
  public let segments: [Segment]
  public let recordedAt: Date
  public let timeZone: TimeZone

  public init(
    noteID: UUID,
    question: String,
    segments: [Segment],
    recordedAt: Date,
    timeZone: TimeZone
  ) {
    self.noteID = noteID
    self.question = question
    self.segments = segments
    self.recordedAt = recordedAt
    self.timeZone = timeZone
  }
}

/// What an Engine returns for a question: a draft answer and what it cost.
public struct AnswerResult: Hashable, Sendable {
  public let draft: AnswerDraft
  public let usage: Usage

  public init(draft: AnswerDraft, usage: Usage) {
    self.draft = draft
    self.usage = usage
  }
}

/// The Engine's proposed answer, before the pipeline validates it.
public struct AnswerDraft: Hashable, Sendable {
  public let text: String
  /// False when the Engine found no answer in the transcript.
  public let isInTranscript: Bool
  /// The Segments the answer is drawn from.
  public let segmentIDs: [Int]

  public init(text: String, isInTranscript: Bool, segmentIDs: [Int]) {
    self.text = text
    self.isInTranscript = isInTranscript
    self.segmentIDs = segmentIDs
  }
}
