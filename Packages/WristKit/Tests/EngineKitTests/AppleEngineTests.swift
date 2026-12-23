import Foundation
import FoundationModels
import NoteKit
import Testing
import WristKitTestSupport

@testable import EngineKit

@Suite struct AppleEngineTests {
  private static func item(_ text: String, segment: Int, quote: String) -> [String: Any] {
    [
      "kind": "commitment",
      "text": text,
      "wristText": text,
      "toDoTitle": "",
      "toDoDetails": "",
      "urgent": false,
      "owner": ["kind": "me", "name": NSNull()],
      "confidence": 0.9,
      "segmentIDs": [segment],
      "quote": quote,
    ]
  }

  private static func note(
    title: String = "Deck for Lan", oneLiner: String? = nil, mode: String = "memo",
    items: [[String: Any]], flags: [[String: Any]] = []
  ) -> [String: Any] {
    [
      "chosenLanguage": "en", "title": title, "oneLiner": oneLiner ?? "\(title).", "mode": mode,
      "items": items, "flags": flags,
    ]
  }

  private static func segments(count: Int, words: Int) -> [Segment] {
    (0..<count).map { index in
      Segment(
        id: index, startMilliseconds: index * 30_000, durationMilliseconds: 30_000,
        text: (["Segment\(index)"] + Array(repeating: "word", count: words)).joined(separator: " "))
    }
  }

  /// Tokens as the scripted model counts them.
  private static func tokens(_ text: String) -> Int { (text.count + 3) / 4 }

  /// A context that holds the `message` of four of `segments` per request,
  /// next to `prompt`, the scripted schema and the room for the answer, but
  /// not the message of five.
  private static func context(
    prompt: EngineKit.Prompt, segments: [Segment], message: ([Segment]) -> String
  ) throws -> Int {
    let four = tokens(message(Array(segments.prefix(4))))
    let five = tokens(message(Array(segments.prefix(5))))
    return tokens(try prompt.text()) + 200 + AppleEngine.answerReserve + (four + five) / 2
  }

  private static func noteContext(_ segments: [Segment], input: EngineInput) throws -> Int {
    try context(prompt: .appleNoteExtraction, segments: segments) {
      NoteSchema.userMessage(segments: $0, input: input)
    }
  }

  private static func answerContext(_ input: QuestionInput) throws -> Int {
    try context(prompt: .answer, segments: input.segments) {
      AnswerSchema.userMessage(input.with(segments: $0))
    }
  }

  private static func engine(
    _ model: ScriptedLanguageModel,
    transcriber: ScriptedTranscriber = ScriptedTranscriber(speech: [:]),
    spokenLanguage: SpokenLanguage = .english
  ) -> AppleEngine {
    AppleEngine(transcriber: transcriber, model: model, spokenLanguage: spokenLanguage)
  }

  // MARK: - Extraction

  @Test func aTranscriptThatFitsIsExtractedInOneRequestWithTheAppleInstructions() async throws {
    let model = ScriptedLanguageModel([
      .content(
        OpenAIReply.json(
          Self.note(items: [Self.item("Send the deck", segment: 0, quote: "Segment0")])),
        TokenUsage(input: 1_200, cachedInput: 0, output: 150))
    ])
    let segments = Self.segments(count: 2, words: 20)

    let result = try await Self.engine(model).extractNote(
      from: segments, input: EngineFixture.input(segments: []))

    let requests = await model.requests
    #expect(requests.count == 1)
    #expect(requests[0].instructions == (try Prompt.appleNoteExtraction.text()))
    #expect(requests[0].prompt.contains("[0] Segment0 word"))
    #expect(requests[0].prompt.contains("[1] Segment1 word"))
    #expect(requests[0].prompt.contains("Monday, 2026-12-14"))
    #expect(result.draft.items.count == 1)
    #expect(
      result.usage
        == Usage(
          audioSeconds: 0,
          tokensByModel: [
            ModelConfiguration.appleOnDevice.id: TokenUsage(
              input: 1_200, cachedInput: 0, output: 150)
          ]))
    #expect(ModelConfiguration.current.cost(of: result.usage) == 0)
  }

  /// #123: from "Um. Okay. Never mind." the on-device model wrote "I'll send
  /// it." and quoted words nobody said.
  @Test func anItemWhoseQuoteWasNeverSaidIsLeftOut() async throws {
    let model = ScriptedLanguageModel([
      ScriptedLanguageModel.content(
        Self.note(items: [
          Self.item("Finish the report", segment: 0, quote: "Yeah, I'll try to..."),
          Self.item("Call Lan", segment: 0, quote: "never mind — I'LL call Lan"),
          Self.item("Send it", segment: 0, quote: ""),
          Self.item("Mind it", segment: 0, quote: "mind I'll cal"),
        ]), input: 100, output: 50)
    ])
    let segments = [
      Segment(
        id: 0, startMilliseconds: 0, durationMilliseconds: 4_000,
        text: "Um. Okay. Never mind, I'll call Lan by 3 pm on Friday.")
    ]

    let result = try await Self.engine(model).extractNote(
      from: segments, input: EngineFixture.input(segments: []))

    #expect(result.draft.items.map(\.text) == ["Call Lan"])
    #expect(result.draft.items.first?.due == .weekday(6, weeksAhead: 0))
    #expect(result.draft.items.first?.dueTime == SpokenTime(hour: 15, minute: 0))
  }

  @Test func aTranscriptLongerThanTheContextIsSplitIntoWindowsAndMergedIntoOneNote() async throws {
    let segments = Self.segments(count: 12, words: 80)
    let input = EngineFixture.input(segments: [], mode: .meeting)
    let context = try Self.noteContext(segments, input: input)
    let windows = 3
    var replies: [ScriptedLanguageModel.Reply] = []
    for window in 0..<windows {
      replies.append(
        ScriptedLanguageModel.content(
          Self.note(
            title: "Part \(window)", mode: "meeting",
            items: [Self.item("Item \(window)", segment: window * 4, quote: "Segment\(window * 4)")]
          ),
          input: 1_000, output: 100))
    }
    replies.append(
      ScriptedLanguageModel.content(
        [
          "chosenLanguage": "en", "title": "Budget review", "oneLiner": "The budget was reviewed.",
          "mode": "meeting",
        ], input: 300, output: 40))
    let model = ScriptedLanguageModel(replies, contextSize: context)

    let result = try await Self.engine(model).extractNote(from: segments, input: input)

    let requests = await model.requests
    #expect(requests.count == windows + 1)
    for request in requests.prefix(windows) {
      let used = Self.tokens(request.instructions) + Self.tokens(request.prompt) + 200
      #expect(used + AppleEngine.answerReserve <= context)
    }
    // Every Segment goes to exactly one window, in order.
    let cited = requests.prefix(windows).map { request in
      segments.filter { request.prompt.contains("[\($0.id)] ") }.map(\.id)
    }
    #expect(cited.flatMap { $0 } == segments.map(\.id))
    #expect(requests[windows].instructions == (try Prompt.appleNoteMerge.text()))
    #expect(requests[windows].prompt.contains("Part 0"))
    #expect(requests[windows].prompt.contains("Part 2"))

    let draft = result.draft
    #expect(draft.title == "Budget review")
    #expect(draft.oneLiner == "The budget was reviewed.")
    #expect(draft.mode == .meeting)
    #expect(draft.segments == segments)
    #expect(draft.items.map(\.text) == ["Item 0", "Item 1", "Item 2"])
    #expect(draft.items.map(\.evidence.segmentIDs) == [[0], [4], [8]])
    #expect(draft.items.map(\.evidence.timestampMilliseconds) == [0, 120_000, 240_000])
    #expect(
      result.usage.tokensByModel[ModelConfiguration.appleOnDevice.id]
        == TokenUsage(input: 3_300, cachedInput: 0, output: 340))
  }

  @Test func aMarkIsSummarisedInTheWindowThatHoldsItsSegments() async throws {
    let segments = Self.segments(count: 12, words: 80)
    let marks = [MarkContext(index: 0, milliseconds: 250_000, segmentIDs: [8, 9])]
    var replies = (0..<3).map { window in
      ScriptedLanguageModel.content(
        Self.note(
          items: [], flags: window == 2 ? [["mark": 0, "summary": "The budget is late."]] : []))
    }
    replies.append(
      ScriptedLanguageModel.content(
        ["chosenLanguage": "en", "title": "T", "oneLiner": "O", "mode": "meeting"]))
    let input = EngineFixture.input(segments: [], marks: marks)
    // The first four Segments hold no Mark; the words at one take 40 tokens.
    let model = ScriptedLanguageModel(
      replies, contextSize: try Self.noteContext(segments, input: input) + 40)

    let draft = try await Self.engine(model).extractNote(from: segments, input: input).draft

    let requests = await model.requests
    #expect(!requests[0].prompt.contains("Mark 0"))
    #expect(requests[2].prompt.contains("Mark 0 at 4:10: Segments 8, 9, at the words \"word"))
    #expect(draft.flags == [DraftFlag(markIndex: 0, summary: "The budget is late.")])
  }

  @Test func aWindowWhoseAnswerOutgrowsTheContextIsSplitAndAskedAgainInHalves() async throws {
    let segments = Self.segments(count: 4, words: 80)
    let input = EngineFixture.input(segments: [], mode: .meeting)
    let model = ScriptedLanguageModel(
      [
        // A model that does not stop generating, until the context is full.
        ScriptedLanguageModel.content(
          Self.note(mode: "meeting", items: []), input: 900, output: 3_000),
        ScriptedLanguageModel.content(
          Self.note(
            mode: "meeting",
            items: [Self.item("Item A", segment: 0, quote: "Segment0")])),
        ScriptedLanguageModel.content(
          Self.note(
            mode: "meeting",
            items: [Self.item("Item B", segment: 2, quote: "Segment2")])),
        ScriptedLanguageModel.content(
          ["chosenLanguage": "en", "title": "Merged", "oneLiner": "Merged.", "mode": "meeting"],
          input: 300, output: 40),
      ], contextSize: try Self.noteContext(segments, input: input))

    let result = try await Self.engine(model).extractNote(from: segments, input: input)

    let requests = await model.requests
    #expect(requests.count == 4)
    #expect(requests[0].prompt.contains("[3] "))
    #expect(requests[1].prompt.contains("[1] ") && !requests[1].prompt.contains("[2] "))
    #expect(requests[2].prompt.contains("[2] ") && !requests[2].prompt.contains("[1] "))
    #expect(requests[3].instructions == (try Prompt.appleNoteMerge.text()))
    #expect(result.draft.title == "Merged")
    #expect(result.draft.items.map(\.text) == ["Item A", "Item B"])
    #expect(result.draft.segments == segments)
  }

  @Test func aSegmentWhoseAnswerAloneOutgrowsTheContextFailsTheNote() async throws {
    let segments = Self.segments(count: 1, words: 80)
    let model = ScriptedLanguageModel([
      ScriptedLanguageModel.content(Self.note(items: []), input: 900, output: 5_000)
    ])

    await #expect(throws: EngineError.incomplete(reason: "context")) {
      try await Self.engine(model).extractNote(
        from: segments, input: EngineFixture.input(segments: []))
    }
    #expect(await model.requests.count == 1)
  }

  @Test func aMergeThatOutgrowsTheContextIsDoneInRoundsOfParts() async throws {
    // One Segment to a window: two of them do not fit, one does.
    let segments = Self.segments(count: 40, words: 80)
    let input = EngineFixture.input(segments: [], mode: .meeting)
    let one = Self.tokens(NoteSchema.userMessage(segments: Array(segments.prefix(1)), input: input))
    let two = Self.tokens(NoteSchema.userMessage(segments: Array(segments.prefix(2)), input: input))
    let context =
      Self.tokens(try Prompt.appleNoteExtraction.text()) + 200 + AppleEngine.answerReserve
      + (one + two) / 2
    let longTitle = String(repeating: "t", count: 60)
    let longOneLiner = String(repeating: "o", count: 140)
    var replies = (0..<40).map { window in
      ScriptedLanguageModel.content(
        Self.note(
          title: "\(longTitle)\(window)", oneLiner: "\(longOneLiner)\(window)", mode: "meeting",
          items: []), input: 900, output: 100)
    }
    replies += (1...8).map { round in
      ScriptedLanguageModel.content(
        [
          "chosenLanguage": "en", "title": "\(longTitle) \(round)",
          "oneLiner": "\(longOneLiner) \(round)", "mode": "meeting",
        ], input: 300, output: 60)
    }
    let model = ScriptedLanguageModel(replies, contextSize: context)

    let result = try await Self.engine(model).extractNote(from: segments, input: input)

    let requests = await model.requests
    let merges = requests.dropFirst(40)
    #expect(
      requests.prefix(40).allSatisfy { $0.instructions == (try? Prompt.appleNoteExtraction.text()) }
    )
    #expect(merges.count > 1)
    for request in merges {
      #expect(request.instructions == (try Prompt.appleNoteMerge.text()))
      let used = Self.tokens(request.instructions) + Self.tokens(request.prompt) + 200
      #expect(used + AppleEngine.answerReserve <= context)
    }
    // The last request merges what the rounds before it wrote.
    #expect(merges.last?.prompt.contains("\(longTitle) \(merges.count - 1)") == true)
    #expect(result.draft.title == "\(longTitle) \(merges.count)")
    #expect(result.draft.oneLiner == "\(longOneLiner) \(merges.count)")
  }

  @Test func aSegmentTooLongForAnyWindowIsRefusedBeforeTheModelIsAsked() async throws {
    let model = ScriptedLanguageModel([], contextSize: 4_096)

    await #expect(throws: EngineError.incomplete(reason: "context")) {
      try await Self.engine(model).extractNote(
        from: Self.segments(count: 1, words: 4_000), input: EngineFixture.input(segments: []))
    }
    #expect(await model.requests.isEmpty)
  }

  // MARK: - Transcription

  @Test func transcribesEverySegmentOnDeviceWithTheWearersVocabulary() async throws {
    let audio = try [EngineFixture.audioFile(), EngineFixture.audioFile()]
    let transcriber = ScriptedTranscriber(speech: [audio[0]: "One.", audio[1]: "Two."])
    let model = ScriptedLanguageModel([ScriptedLanguageModel.content(Self.note(items: []))])
    let input = EngineFixture.input(
      segments: [
        SegmentAudio(id: 0, audio: audio[0], startMilliseconds: 0, durationMilliseconds: 4_000),
        SegmentAudio(id: 1, audio: audio[1], startMilliseconds: 4_000, durationMilliseconds: 3_000),
      ], vocabulary: ["Lan", "Minh"])

    let result = try await Self.engine(model, transcriber: transcriber).makeNote(from: input)

    let calls = await transcriber.calls
    #expect(Set(calls.map(\.audio)) == Set(audio))
    #expect(calls.allSatisfy { $0.vocabulary == ["Lan", "Minh"] && $0.language == .english })
    #expect(result.draft.segments.map(\.text) == ["One.", "Two."])
    #expect(result.usage.audioSeconds == 0)
  }

  /// The Note language says what a Note is written in, never what was said
  /// (ADR-0010): speech is heard in the Wearer's spoken language.
  @Test(arguments: [
    (NoteLanguage.automatic, SpokenLanguage.vietnamese),
    (.automatic, .english),
    (.english, .vietnamese),
    (.vietnamese, .english),
  ])
  func transcribesInTheWearersSpokenLanguageWhateverTheNoteLanguage(
    noteLanguage: NoteLanguage, spoken: SpokenLanguage
  ) async throws {
    let audio = try EngineFixture.audioFile()
    let transcriber = ScriptedTranscriber(speech: [audio: "Xin chào."])
    let model = ScriptedLanguageModel([ScriptedLanguageModel.content(Self.note(items: []))])

    _ = try await Self.engine(model, transcriber: transcriber, spokenLanguage: spoken).makeNote(
      from: EngineFixture.input(
        segments: [
          SegmentAudio(id: 0, audio: audio, startMilliseconds: 0, durationMilliseconds: 4_000)
        ], noteLanguage: noteLanguage))

    #expect(await transcriber.calls.map(\.language) == [spoken])
  }

  @Test(arguments: [
    (["vi-VN", "en-US"], SpokenLanguage.vietnamese),
    (["en-VN", "vi-VN"], .english),
    (["fr-FR", "vi"], .vietnamese),
    (["fr-FR"], .english),
  ])
  func theWearersSpokenLanguageIsTheirFirstPreferredOfEnglishAndVietnamese(
    preferred: [String], expected: SpokenLanguage
  ) {
    #expect(SpokenLanguage.preferred(preferred) == expected)
  }

  @Test func aTranscriberWithoutTheLanguageFailsTheNoteWithoutAskingTheModel() async throws {
    let audio = try EngineFixture.audioFile()
    let model = ScriptedLanguageModel([])

    await #expect(throws: EngineError.unsupportedLanguage) {
      try await Self.engine(
        model, transcriber: ScriptedTranscriber(speech: [:], failure: .unsupportedLanguage)
      ).makeNote(
        from: EngineFixture.input(segments: [
          SegmentAudio(id: 0, audio: audio, startMilliseconds: 0, durationMilliseconds: 4_000)
        ]))
    }
    #expect(await model.requests.isEmpty)
  }

  // MARK: - Model errors

  @Test(arguments: [
    (LanguageModelError.guardrailViolation(.init(debugDescription: "x")), EngineError.refused),
    (
      LanguageModelError.unsupportedLanguageOrLocale(
        .init(languageCode: .vietnamese, debugDescription: "x")),
      EngineError.unsupportedLanguage
    ),
    (LanguageModelError.timeout(.init(debugDescription: "x")), EngineError.modelUnavailable),
  ])
  func modelErrorsBecomeEngineErrors(error: LanguageModelError, expected: EngineError)
    async throws
  {
    let model = ScriptedLanguageModel([.failure(error)])

    await #expect(throws: expected) {
      try await Self.engine(model).extractNote(
        from: Self.segments(count: 1, words: 5), input: EngineFixture.input(segments: []))
    }
  }

  @Test func assetsThatAreNotReadyAreARetryableUnavailableModel() async throws {
    let model = ScriptedLanguageModel([
      .failure(SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "x")))
    ])

    let error = await #expect(throws: EngineError.self) {
      try await Self.engine(model).extractNote(
        from: Self.segments(count: 1, words: 5), input: EngineFixture.input(segments: []))
    }
    #expect(error == .modelUnavailable)
    #expect(error?.isRetryable == true)
  }

  @Test func contentThatIsNotANoteIsMalformed() async throws {
    let model = ScriptedLanguageModel([ScriptedLanguageModel.content(["title": "Only a title"])])

    await #expect(throws: EngineError.malformedResponse) {
      try await Self.engine(model).extractNote(
        from: Self.segments(count: 1, words: 5), input: EngineFixture.input(segments: []))
    }
  }

  // MARK: - Answers (#43)

  private static func question(_ segments: [Segment]) -> QuestionInput {
    QuestionInput(
      noteID: UUID(), question: "Where?", segments: segments,
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600), timeZone: .gmt)
  }

  @Test func answersWithTheAnswerInstructionsAndOnlyTheTranscriptAndTheQuestion() async throws {
    let model = ScriptedLanguageModel([
      ScriptedLanguageModel.content(
        ["inTranscript": true, "answer": "Segment one.", "segmentIDs": [1]], input: 400,
        output: 20)
    ])
    let input = QuestionInput(
      noteID: UUID(), question: "What was said second?",
      segments: Self.segments(count: 2, words: 3),
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600), timeZone: .gmt)

    let result = try await Self.engine(model).answer(input)

    let request = try #require(await model.requests.first)
    #expect(request.instructions == (try Prompt.answer.text()))
    #expect(request.prompt == AnswerSchema.userMessage(input))
    #expect(
      result.draft == AnswerDraft(text: "Segment one.", isInTranscript: true, segmentIDs: [1]))
    #expect(
      result.usage
        == Usage(
          audioSeconds: 0,
          tokensByModel: [
            ModelConfiguration.appleOnDevice.id: TokenUsage(input: 400, cachedInput: 0, output: 20)
          ]))
  }

  @Test func aLongTranscriptIsAskedWindowByWindowUntilOneHoldsTheAnswer() async throws {
    let segments = Self.segments(count: 12, words: 80)
    let model = ScriptedLanguageModel(
      [
        ScriptedLanguageModel.content(
          ["inTranscript": false, "answer": "Not here.", "segmentIDs": [Int]()]),
        ScriptedLanguageModel.content(
          ["inTranscript": true, "answer": "In window two.", "segmentIDs": [5]]),
      ], contextSize: try Self.answerContext(Self.question(segments)))

    let result = try await Self.engine(model).answer(Self.question(segments))

    #expect(await model.requests.count == 2)
    #expect(
      result.draft == AnswerDraft(text: "In window two.", isInTranscript: true, segmentIDs: [5]))
    #expect(result.usage.tokensByModel[ModelConfiguration.appleOnDevice.id]?.input == 1_800)
  }

  @Test func anAnswerWindowThatOutgrowsTheContextIsSplitAndAskedAgainInHalves() async throws {
    let segments = Self.segments(count: 4, words: 80)
    let model = ScriptedLanguageModel(
      [
        ScriptedLanguageModel.content(
          ["inTranscript": false, "answer": "x", "segmentIDs": [Int]()], input: 900,
          output: 3_000),
        ScriptedLanguageModel.content(
          ["inTranscript": false, "answer": "Not here.", "segmentIDs": [Int]()]),
        ScriptedLanguageModel.content(
          ["inTranscript": true, "answer": "In the second half.", "segmentIDs": [3]]),
      ], contextSize: try Self.answerContext(Self.question(segments)))

    let result = try await Self.engine(model).answer(Self.question(segments))

    let requests = await model.requests
    #expect(requests.count == 3)
    #expect(requests[1].prompt.contains("[1] ") && !requests[1].prompt.contains("[2] "))
    #expect(requests[2].prompt.contains("[2] ") && !requests[2].prompt.contains("[1] "))
    #expect(
      result.draft
        == AnswerDraft(text: "In the second half.", isInTranscript: true, segmentIDs: [3]))
  }

  @Test func noWindowHoldingTheAnswerIsNotInTheTranscript() async throws {
    let segments = Self.segments(count: 12, words: 80)
    let notHere = ScriptedLanguageModel.content(
      ["inTranscript": false, "answer": "The recording doesn't say.", "segmentIDs": [Int]()])
    let model = ScriptedLanguageModel(
      [notHere, notHere, notHere], contextSize: try Self.answerContext(Self.question(segments)))

    let draft = try await Self.engine(model).answer(Self.question(segments)).draft

    #expect(await model.requests.count == 3)
    #expect(
      draft
        == AnswerDraft(text: "The recording doesn't say.", isInTranscript: false, segmentIDs: []))
  }
}
