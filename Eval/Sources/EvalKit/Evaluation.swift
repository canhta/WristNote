import AVFoundation
import EngineKit
import Foundation
import NoteKit
import PipelineKit

/// Runs an Engine over a folder of fixtures (one folder each, holding
/// `audio.m4a` and a schema 2 `gold.json`) and scores every fixture by stage:
/// the Engine's transcript against the reference transcript, its Note
/// against the gold Note end to end, and a second Note extracted from the
/// reference transcript. With a judge, Items match by its verdicts and the
/// judge checks each Note against the gold questions (QAG); without one, by
/// the keyword rule. The whole folder runs `runs` times, because one run
/// hides how much an Engine varies.
public struct Evaluation: Sendable {
  public let fixtures: URL
  public let configuration: ModelConfiguration
  /// Whether each fixture's vocabulary goes to the Engine.
  public let keywords: Bool
  /// How many times every fixture runs; at least 1.
  public let runs: Int
  /// Which fixtures of the folder run, by their place in the taxonomy.
  public let filter: FixtureFilter
  /// Run only this many fixtures, spread over the taxonomy.
  public let sample: Int?
  /// A built-in Template to write every Note with, in the fixture's language;
  /// `nil` writes it with Default. A Template variant carries its own.
  public let builtInTemplate: TemplateID?
  /// With `.reference` the Engine hears no audio: the Note scored end to end
  /// is the one it extracts from the reference transcript. Live and replayed
  /// transcription are the Engine's business.
  public let transcription: TranscriptionSource
  /// Where the run puts the Segment audio it cuts; removed when the run ends,
  /// whether it finishes or throws.
  public let scratch: URL

  public init(
    fixtures: URL, configuration: ModelConfiguration, keywords: Bool = true, runs: Int = 1,
    filter: FixtureFilter = .all, sample: Int? = nil, builtInTemplate: TemplateID? = nil,
    transcription: TranscriptionSource = .live,
    scratch: URL = FileManager.default.temporaryDirectory
  ) {
    self.scratch = scratch
    self.fixtures = fixtures
    self.configuration = configuration
    self.keywords = keywords
    self.runs = max(runs, 1)
    self.filter = filter
    self.sample = sample
    self.builtInTemplate = builtInTemplate
    self.transcription = transcription
  }

  public func run(_ engine: any Engine, judge: (any Judge)? = nil) async throws
    -> EvalReport
  {
    let segmentRoot =
      scratch
      .appending(path: "eval-segments-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: segmentRoot) }
    var reports: [RunReport] = []
    for run in 1...runs {
      var results: [FixtureResult] = []
      for folder in try fixtureFolders() {
        let segmentFolder = segmentRoot.appending(path: "run-\(run)", directoryHint: .isDirectory)
          .appending(path: folder.lastPathComponent, directoryHint: .isDirectory)
        results.append(
          try await self.run(engine, judge: judge, on: folder, segmentFolder: segmentFolder))
      }
      reports.append(RunReport(results: results))
    }
    return EvalReport(runs: reports)
  }

  /// The names of the fixtures in the folder: those holding a `gold.json`.
  /// Throws `NoFixtures` when there are none.
  public func fixtureNames() throws -> [String] {
    try fixtureFolders().map(\.lastPathComponent)
  }

  /// How many fixtures' gold Notes a human has not reviewed yet.
  public func unreviewedFixtureCount() throws -> Int {
    try fixtureFolders().filter { try !fixture(in: $0).gold.reviewed }.count
  }

  /// The fixture in `folder`. A Template variant's base fixture is in the
  /// dev folder beside this set's.
  func fixture(in folder: URL) throws -> Fixture {
    try Fixture.load(
      folder,
      devFolder: fixtures.deletingLastPathComponent()
        .appending(path: FixtureSet.dev.rawValue, directoryHint: .isDirectory))
  }

  private func fixtureFolders() throws -> [URL] {
    let contents =
      (try? FileManager.default.contentsOfDirectory(
        at: fixtures, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
    let folders =
      contents
      .filter(Fixture.exists(in:))
      .sorted { $0.lastPathComponent < $1.lastPathComponent }
    guard !folders.isEmpty else { throw NoFixtures(folder: fixtures.path()) }
    guard filter != .all || sample != nil else { return folders }
    let golds = try folders.map { (name: $0.lastPathComponent, gold: try fixture(in: $0).gold) }
    var chosen = golds.filter { filter.matches($0.gold) }
    guard !chosen.isEmpty else { throw NoFixturesMatch(folder: fixtures.path()) }
    if let sample { chosen = FixtureFilter.sample(sample, of: chosen) }
    let names = Set(chosen.map(\.name))
    return folders.filter { names.contains($0.lastPathComponent) }
  }

  private func run(
    _ engine: any Engine,
    judge: (any Judge)?,
    on folder: URL,
    segmentFolder: URL
  ) async throws -> FixtureResult {
    let fixture = try fixture(in: folder)
    let gold = fixture.gold
    let audio = fixture.audio
    // The fixture goes to the Engine in Segments, as the pipeline sends it.
    let turns = transcription == .reference ? [] : try await HeardVoices.shared.turns(in: audio)
    let segmented = try Segmenter().segment(audio, turns: turns, into: segmentFolder)
    let duration = try Self.durationMilliseconds(of: audio)
    let marks = FlaggedMarks.contexts(
      marks: (gold.marks ?? []).map(\.milliseconds), segments: segmented.segments,
      mappedThrough: segmented.offsetMap)
    let noteTemplate = try template(for: gold)
    func input(marks: [MarkContext], segments: [SegmentAudio]? = nil) -> EngineInput {
      EngineInput(
        noteID: Self.noteID(forRecording: audio.deletingLastPathComponent().lastPathComponent),
        segments: segments ?? segmented.segments,
        durationMilliseconds: duration,
        mode: gold.mode,
        recordedAt: gold.recordedAt,
        timeZone: gold.recordingTimeZone,
        vocabulary: keywords ? gold.vocabulary : [],
        marks: marks,
        eventTitle: gold.eventTitle ?? ""
      )
    }
    let name = fixture.name
    let started = ContinuousClock.now
    func extractFromReference() async throws -> EngineResult {
      try await engine.extractNote(
        from: Self.referenceSegments(gold.transcript, durationMilliseconds: duration),
        input: input(
          marks: [],
          segments: Self.referenceAudio(
            gold.transcript, durationMilliseconds: duration, audio: audio)))
    }
    do {
      let heard = transcription != .reference
      let extracted =
        heard
        ? try await engine.makeNote(from: input(marks: marks)) : try await extractFromReference()
      // The Template's sections come from the summary pass, as in the app
      // (ADR-0012); with Default there is no pass.
      let result = try await engine.addingSections(
        to: extracted, noteID: input(marks: []).noteID,
        mode: gold.mode.known(durationMilliseconds: duration) ?? extracted.draft.mode,
        noteLanguage: .automatic, template: noteTemplate)
      let elapsed = ContinuousClock.now - started
      let reference = heard ? try await extractFromReference() : result
      let judgement = try await Judgement.live(
        gold: gold, made: result.draft, reference: reference.draft, judge: judge)
      return Self.result(
        name: name, gold: gold, durationMilliseconds: duration, made: result,
        extracted: extracted.draft, reference: reference,
        judgement: judgement, marks: heard ? marks : [], heardAudio: heard, elapsed: elapsed,
        configuration: configuration)
    } catch {
      return FixtureResult(
        name: name, mode: gold.mode, language: gold.language, condition: gold.condition,
        outcome: .failed(String(describing: error)), elapsed: ContinuousClock.now - started)
    }
  }

  /// The Template a fixture's Note is written with: its variant's, else the
  /// built-in this run applies to every fixture, else Default.
  func template(for gold: GoldNote) throws -> Template {
    if let variant = gold.variant { return variant.template }
    let language = TemplateLanguage(rawValue: gold.expectedLanguage.rawValue) ?? .english
    guard let builtInTemplate else { return .default(in: language) }
    guard let template = Template.builtIn(builtInTemplate, in: language) else {
      throw UnknownTemplate(id: builtInTemplate.rawValue)
    }
    return template
  }

  /// One fixture scored: the Note the Engine made from the audio and the one
  /// it extracted from the reference transcript, against the gold Note, with
  /// Items matched as `judgement` says. A live run and a replay of a cassette
  /// score through this, so there is one scorer. Without `heardAudio` the two
  /// Notes are one extraction from the reference transcript: no Mark is
  /// scored, and its cost is counted once.
  static func result(
    name: String, gold: GoldNote, durationMilliseconds duration: Int, made result: EngineResult,
    extracted: NoteDraft?, reference: EngineResult, judgement: Judgement, marks: [MarkContext] = [],
    heardAudio: Bool = true, elapsed: Duration, configuration: ModelConfiguration
  ) -> FixtureResult {
    let transcript = result.draft.segments.map(\.text).joined(separator: "\n")
    let referenceUsage = heardAudio ? reference.usage : Usage(audioSeconds: 0, tokensByModel: [:])
    let score = FixtureScore(
      transcription: TranscriptionScore(
        reference: gold.transcript, hypothesis: transcript, entities: gold.entities),
      endToEnd: ExtractionScore(
        draft: result.draft, gold: gold, equivalence: judgement.endToEnd),
      onReference: ExtractionScore(
        draft: reference.draft, gold: gold, equivalence: judgement.onReference),
      faithfulness: judgement.faithfulness,
      adherence: judgement.adherence,
      marks: heardAudio && gold.marks?.isEmpty == false
        ? MarkScore(draft: result.draft, gold: gold, contexts: marks) : nil,
      recordingSeconds: Double(duration) / 1000)
    return FixtureResult(
      name: name,
      mode: gold.mode,
      language: gold.language,
      condition: gold.condition,
      outcome: .scored(
        FixtureResult.Scored(
          score: score, gold: gold, draft: result.draft, extracted: extracted,
          referenceDraft: reference.draft,
          markContexts: marks, usage: result.usage, cost: configuration.cost(of: result.usage),
          referenceCost: configuration.cost(of: referenceUsage),
          referenceUsage: referenceUsage)),
      elapsed: elapsed
    )
  }

  /// The reference transcript as Segments, one per line, spread evenly over
  /// the Recording, so an Engine can extract from it.
  static func referenceSegments(_ lines: [ReferenceLine], durationMilliseconds: Int) -> [Segment] {
    let each = lines.isEmpty ? 0 : durationMilliseconds / lines.count
    return lines.enumerated().map { index, line in
      Segment(
        id: index, startMilliseconds: index * each, durationMilliseconds: each, text: line.text)
    }
  }

  /// `referenceSegments` as the Engine is given them, each with its speaker when
  /// the transcript names two or more: the speakers an extraction gets when
  /// every voice is told apart. No audio is read from them.
  static func referenceAudio(
    _ lines: [ReferenceLine], durationMilliseconds: Int, audio: URL
  ) -> [SegmentAudio] {
    let speakers = Set(lines.compactMap(\.speaker)).sorted()
    return zip(lines, referenceSegments(lines, durationMilliseconds: durationMilliseconds)).map {
      line, segment in
      let speaker = speakers.count > 1 ? line.speaker.flatMap { speakers.firstIndex(of: $0) } : nil
      return SegmentAudio(
        id: segment.id, audio: audio, startMilliseconds: segment.startMilliseconds,
        durationMilliseconds: segment.durationMilliseconds,
        turns: speaker.map {
          [
            SpeakerTurn(
              startMilliseconds: 0, endMilliseconds: segment.durationMilliseconds, speaker: $0)
          ]
        } ?? [])
    }
  }

  static func durationMilliseconds(of audio: URL) throws -> Int {
    let file = try AVAudioFile(forReading: audio)
    return Int((Double(file.length) / file.processingFormat.sampleRate * 1000).rounded())
  }
}

/// The folder holds no fixture to run.
public struct NoFixtures: Error, CustomStringConvertible {
  public let folder: String
  public var description: String {
    "no fixtures (folders with a gold.json or variant.json) in \(folder)"
  }
}

/// A run was asked to write Notes with a built-in Template that does not exist.
public struct UnknownTemplate: Error, CustomStringConvertible {
  public let id: String
  public var description: String { "no built-in Template \"\(id)\"" }
}

/// The folder has fixtures, but none in the cells `--filter` names.
public struct NoFixturesMatch: Error, CustomStringConvertible {
  public let folder: String
  public var description: String { "no fixture in \(folder) matches --filter" }
}

/// One fixture scored by stage (ADR-0009).
public struct FixtureScore: Codable, Hashable, Sendable {
  /// The Engine's transcript against the reference transcript.
  public let transcription: TranscriptionScore
  /// The Engine's Note from the audio: what the Wearer gets.
  public let endToEnd: ExtractionScore
  /// A Note extracted from the reference transcript: the prompt and model
  /// alone. Its gap to `endToEnd` is what transcription costs.
  public let onReference: ExtractionScore
  /// How many gold questions the end-to-end Note answers, by the judge
  /// (QAG); `nil` when the run has no judge.
  public let faithfulness: FaithfulnessCounts?
  /// How many of the Template's requested sections the Note has and follows,
  /// by the judge; `nil` for a fixture with no Template variant, or no judge.
  public let adherence: AdherenceCounts?
  /// How the Note's flags compare with the fixture's Marks; `nil` for a
  /// fixture with no Marks.
  public let marks: MarkScore?
  /// The length of the Recording.
  public let recordingSeconds: Double

  public init(
    transcription: TranscriptionScore, endToEnd: ExtractionScore, onReference: ExtractionScore,
    faithfulness: FaithfulnessCounts? = nil, adherence: AdherenceCounts? = nil,
    marks: MarkScore? = nil, recordingSeconds: Double
  ) {
    self.transcription = transcription
    self.endToEnd = endToEnd
    self.onReference = onReference
    self.faithfulness = faithfulness
    self.adherence = adherence
    self.marks = marks
    self.recordingSeconds = recordingSeconds
  }
}

/// What one fixture produced.
public struct FixtureResult: Hashable, Sendable {
  public struct Scored: Hashable, Sendable {
    public let score: FixtureScore
    public let gold: GoldNote
    public let draft: NoteDraft
    /// The Note extraction wrote in this run, before the summary pass added
    /// a Template's sections: the same fixture's Note without the Template
    /// (ADR-0012). Nil when the result is replayed from a cassette, which
    /// keeps only the Note as made.
    public let extracted: NoteDraft?
    /// The Note extracted from the reference transcript.
    public let referenceDraft: NoteDraft
    /// The Marks the Engine was given: those with speech around them.
    public let markContexts: [MarkContext]
    /// What making the Note from the audio used and cost: the Wearer's cost.
    public let usage: Usage
    public let cost: Decimal?
    /// What the extra extraction from the reference transcript cost.
    public let referenceCost: Decimal?
    /// What that extraction used.
    public let referenceUsage: Usage
  }

  public enum Outcome: Hashable, Sendable {
    case scored(Scored)
    /// The Engine failed; carries the error, never Note content or a key.
    case failed(String)
  }

  public let name: String
  /// Where the fixture sits in the taxonomy: its Mode and language mix and the
  /// condition it was made under.
  public let mode: Mode
  public let language: LanguageMix
  public let condition: Condition
  public let outcome: Outcome
  /// How long making the Note from the audio took.
  public let elapsed: Duration

  public var scored: Scored? {
    if case .scored(let scored) = outcome { scored } else { nil }
  }
}

/// Every fixture's result in one run and the pooled totals.
public struct RunReport: Hashable, Sendable {
  public let results: [FixtureResult]

  public var scores: [FixtureScore] { results.compactMap(\.scored?.score) }

  public var total: RunTotals { RunTotals(scores) }

  /// The kinds of fixture in the run, from the part of each fixture's name
  /// before its first `-` (`memo`, `meeting`, `lecture`), sorted.
  public var groups: [String] {
    Set(results.map { Self.group(of: $0.name) }).sorted()
  }

  /// The pooled totals of one kind of fixture.
  public func total(group: String) -> RunTotals {
    RunTotals(results.filter { Self.group(of: $0.name) == group }.compactMap(\.scored?.score))
  }

  static func group(of name: String) -> String {
    String(name.prefix { $0 != "-" })
  }

  /// How many fixtures there are of each kind and language mix, keyed
  /// `<kind>/<language>` (`meeting/mixed`).
  public var fixturesByKindAndLanguage: [String: Int] {
    Dictionary(
      results.map { ("\(Self.group(of: $0.name))/\($0.language.rawValue)", 1) },
      uniquingKeysWith: +)
  }

  /// What making the Notes cost, or `nil` when any scored fixture's cost is
  /// unknown.
  public var endToEndCost: Decimal? {
    Self.sum(results.compactMap(\.scored).map(\.cost))
  }

  /// Everything the run spent, the reference extractions included.
  public var totalCost: Decimal? {
    let scored = results.compactMap(\.scored)
    return Self.sum(scored.map(\.cost) + scored.map(\.referenceCost))
  }

  /// Making the Notes' cost per hour of Recording.
  public var costPerRecordingHour: Decimal? {
    let hours = total.recordingHours
    guard hours > 0, let endToEndCost else { return nil }
    return endToEndCost / Decimal(hours)
  }

  private static func sum(_ costs: [Decimal?]) -> Decimal? {
    var sum = Decimal(0)
    for cost in costs {
      guard let cost else { return nil }
      sum += cost
    }
    return sum
  }

  public var failures: Int { results.count - scores.count }
}

/// Fixture scores pooled: edits, counts and errors summed, so every rate is
/// over the whole set rather than an average of rates.
public struct RunTotals: Codable, Hashable, Sendable {
  public let transcription: TranscriptionScore
  public let endToEnd: ExtractionTotals
  public let onReference: ExtractionTotals
  /// Gold questions answered, over the fixtures the judge checked.
  public let faithfulness: FaithfulnessCounts
  /// Template sections asked for, present and followed, over the Template
  /// variants the judge checked.
  public let adherence: AdherenceCounts
  /// Marks and flags, over the fixtures that have Marks.
  public let marks: MarkCounts
  public let recordingSeconds: Double

  public init(_ scores: [FixtureScore]) {
    transcription = .total(scores.map(\.transcription))
    endToEnd = ExtractionTotals(scores.map(\.endToEnd))
    onReference = ExtractionTotals(scores.map(\.onReference))
    faithfulness = scores.compactMap(\.faithfulness).reduce(.zero, +)
    adherence = scores.compactMap(\.adherence).reduce(.zero, +)
    marks = scores.compactMap(\.marks?.counts).reduce(.zero, +)
    recordingSeconds = scores.map(\.recordingSeconds).reduce(0, +)
  }

  public var recordingHours: Double { recordingSeconds / 3600 }

  /// The headline for the Wearer: critical errors per hour of Recording, end
  /// to end; 0 with no Recording.
  public var criticalErrorsPerHour: Double {
    recordingHours == 0 ? 0 : Double(endToEnd.criticalErrors) / recordingHours
  }
}

/// Extraction scores pooled over fixtures.
public struct ExtractionTotals: Codable, Hashable, Sendable {
  /// Counts per kind, keyed by `ItemKind` raw value.
  public let kinds: [String: KindCounts]
  public let owner: OwnerCounts
  public let due: DueCounts
  public let grounding: GroundingCounts
  /// Errors per kind of error, keyed by `ItemErrorKind` raw value.
  public let errors: [String: Int]
  public let notes: Int
  /// Notes within every hard limit.
  public let notesPassing: Int

  public init(_ scores: [ExtractionScore]) {
    var kinds: [String: KindCounts] = [:]
    var errors: [String: Int] = [:]
    for score in scores {
      kinds.merge(score.kinds, uniquingKeysWith: +)
      for error in score.errors { errors[error.kind.rawValue, default: 0] += 1 }
    }
    self.kinds = kinds
    self.errors = errors
    owner = scores.map(\.owner).reduce(.zero, +)
    due = scores.map(\.due).reduce(.zero, +)
    grounding = scores.map(\.grounding).reduce(.zero, +)
    notes = scores.count
    notesPassing = scores.filter(\.note.passes).count
  }

  public func counts(of kind: ItemKind) -> KindCounts { kinds[kind.rawValue] ?? .zero }

  public var total: KindCounts { kinds.values.reduce(.zero, +) }

  public func errors(_ severity: Severity) -> Int {
    errors.filter { ItemErrorKind(rawValue: $0.key)?.severity == severity }.values.reduce(0, +)
  }

  public var criticalErrors: Int { errors(.critical) }

  public var weightedErrors: Int {
    errors.compactMap { key, count in
      ItemErrorKind(rawValue: key).map { $0.severity.weight * count }
    }
    .reduce(0, +)
  }
}

/// A headline number of a run (ADR-0009), read from its pooled totals.
public enum Metric: String, CaseIterable, Codable, Sendable {
  case criticalErrorsPerHour
  case itemF1
  case commitmentRecall
  case unsupportedItemRate
  case wordErrorRate
  case syllableErrorRate
  case foldedSyllableErrorRate
  case entityRecall
  case ownerAccuracy
  case dueAccuracy
  /// Item F1 of the Note extracted from the reference transcript.
  case referenceItemF1
  case notesPassingChecks
  /// Gold questions the Note answers, by the judge (QAG faithfulness).
  case questionsAnswered
  /// The share of the sections a Template asked for that the Note has.
  case sectionsPresent
  /// The share of the sections a Template asked for that the Note has and
  /// that follow the focus and the Template's instructions, by the judge.
  case templateAdherence
  /// The share of Marks with speech around them that got exactly one flag.
  case marksFlaggedOnce
  /// The share of Marks with nothing said around them that got no flag.
  case quietMarksUnflagged
  /// The share of flags that say nothing the Mark's window does not.
  case flagsInWindow
  /// The share of Marks with speech around them whose flag has the terms the
  /// gold flag requires.
  case flagsOnTheMoment

  public var label: String {
    switch self {
    case .criticalErrorsPerHour: "Critical errors/h"
    case .itemF1: "Item F1"
    case .commitmentRecall: "Commitment recall"
    case .unsupportedItemRate: "Unsupported Items"
    case .wordErrorRate: "WER (en)"
    case .syllableErrorRate: "SyER (vi)"
    case .foldedSyllableErrorRate: "SyER folded (vi)"
    case .entityRecall: "Entity recall"
    case .ownerAccuracy: "Owner accuracy"
    case .dueAccuracy: "Due accuracy"
    case .referenceItemF1: "Item F1 on ref"
    case .notesPassingChecks: "Notes within limits"
    case .questionsAnswered: "Questions answered"
    case .sectionsPresent: "Sections present"
    case .templateAdherence: "Template adherence"
    case .marksFlaggedOnce: "Marks flagged once"
    case .quietMarksUnflagged: "Quiet Marks unflagged"
    case .flagsInWindow: "Flags within window"
    case .flagsOnTheMoment: "Flags on the moment"
    }
  }

  public var higherIsBetter: Bool {
    switch self {
    case .criticalErrorsPerHour, .unsupportedItemRate, .wordErrorRate, .syllableErrorRate,
      .foldedSyllableErrorRate:
      false
    default: true
    }
  }

  /// Whether the value is a rate printed as a percentage.
  public var isRate: Bool { self != .criticalErrorsPerHour }

  /// The value in `totals`, or `nil` when it does not apply (no English for
  /// a WER, no Vietnamese for a SyER, nothing scored).
  public func value(in totals: RunTotals) -> Double? {
    guard totals.endToEnd.notes > 0 else { return nil }
    return switch self {
    case .criticalErrorsPerHour: totals.criticalErrorsPerHour
    case .itemF1: totals.endToEnd.total.f1
    case .commitmentRecall: totals.endToEnd.counts(of: .commitment).recall
    case .unsupportedItemRate: totals.endToEnd.grounding.unsupportedRate
    case .wordErrorRate: totals.transcription.wordErrorRate
    case .syllableErrorRate: totals.transcription.syllableErrorRate
    case .foldedSyllableErrorRate: totals.transcription.foldedSyllableErrorRate
    case .entityRecall: totals.transcription.entityRecall
    case .ownerAccuracy: totals.endToEnd.owner.accuracy
    case .dueAccuracy: totals.endToEnd.due.accuracy
    case .referenceItemF1: totals.onReference.total.f1
    case .notesPassingChecks: Double(totals.endToEnd.notesPassing) / Double(totals.endToEnd.notes)
    case .questionsAnswered: totals.faithfulness.rate
    case .sectionsPresent: totals.adherence.presentRate
    case .templateAdherence: totals.adherence.adheredRate
    case .marksFlaggedOnce: totals.marks.flaggedOnceRate
    case .quietMarksUnflagged: totals.marks.quietUnflaggedRate
    case .flagsInWindow: totals.marks.inWindowRate
    case .flagsOnTheMoment: totals.marks.onTheMomentRate
    }
  }
}

/// One number across the runs: each run's value, their mean and the worst.
public struct RunSpread: Codable, Hashable, Sendable {
  public let perRun: [Double]
  public let mean: Double
  /// The run furthest from the target: the lowest for a number that should be
  /// high, the highest for one that should be low.
  public let worst: Double

  init(_ perRun: [Double], higherIsBetter: Bool) {
    self.perRun = perRun
    mean = perRun.isEmpty ? 0 : perRun.reduce(0, +) / Double(perRun.count)
    worst = (higherIsBetter ? perRun.min() : perRun.max()) ?? 0
  }
}

/// Every run of the fixtures, with the variance between them.
public struct EvalReport: Hashable, Sendable {
  public let runs: [RunReport]

  public var groups: [String] {
    Set(runs.flatMap(\.groups)).sorted()
  }

  /// `metric` in every run, or `nil` when it applies to no run. Only one
  /// kind of fixture (`memo`, `meeting`, `lecture`) when `group` is given.
  public func spread(of metric: Metric, group: String? = nil) -> RunSpread? {
    let values = runs.compactMap { run in
      metric.value(in: group.map(run.total(group:)) ?? run.total)
    }
    return values.isEmpty ? nil : RunSpread(values, higherIsBetter: metric.higherIsBetter)
  }

  /// Everything every run spent, or `nil` when any cost is unknown.
  public var totalCost: Decimal? {
    var sum = Decimal(0)
    for run in runs {
      guard let cost = run.totalCost else { return nil }
      sum += cost
    }
    return sum
  }

  /// What making one fixture's Note cost, averaged, or `nil` when any cost is
  /// unknown or nothing scored.
  public var meanCostPerFixture: Decimal? {
    var sum = Decimal(0)
    for run in runs {
      guard let cost = run.endToEndCost else { return nil }
      sum += cost
    }
    return scored == 0 ? nil : sum / Decimal(scored)
  }

  /// What making the Notes cost per hour of Recording, over every run.
  public var costPerRecordingHour: Decimal? {
    var cost = Decimal(0)
    var hours = 0.0
    for run in runs {
      guard let runCost = run.endToEndCost else { return nil }
      cost += runCost
      hours += run.total.recordingHours
    }
    return hours == 0 ? nil : cost / Decimal(hours)
  }

  /// The seconds making every fixture's Note took in every run, added up.
  public var totalSeconds: Double {
    runs.flatMap(\.results).map {
      Double($0.elapsed.components.seconds) + Double($0.elapsed.components.attoseconds) / 1e18
    }.reduce(0, +)
  }

  /// The seconds making one fixture's Note took, averaged over every fixture
  /// of every run, failed ones included.
  public var meanSecondsPerFixture: Double {
    let results = runs.flatMap(\.results)
    guard !results.isEmpty else { return 0 }
    let seconds = results.map {
      Double($0.elapsed.components.seconds) + Double($0.elapsed.components.attoseconds) / 1e18
    }
    return seconds.reduce(0, +) / Double(results.count)
  }

  public var scored: Int { runs.map(\.scores.count).reduce(0, +) }

  public var failures: Int { runs.map(\.failures).reduce(0, +) }
}
