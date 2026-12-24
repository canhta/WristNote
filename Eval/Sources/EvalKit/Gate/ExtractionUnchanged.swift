import EngineKit
import Foundation
import NoteKit

/// The gate's offline check that a Template never reaches extraction
/// (ADR-0012, #102). For every dev fixture, the app's OpenAI Engine extracts
/// from the reference transcript under Default and under each built-in, and
/// then runs the summary pass, against a transport that records each request
/// and answers with a fixed reply. Nothing leaves the Mac.
///
/// It passes when the extraction prompt is `note-extraction.v6`, every
/// extraction request is byte-for-byte the one Default sends, Default sends
/// nothing more, and a built-in's Note differs from Default's only in its
/// sections: so a Default Note is exactly the Note the app wrote before
/// Templates, and no Template can change an Item.
enum ExtractionUnchanged {
  static let name = "Templates never reach extraction"

  static func check(devFolder: URL, configuration: ModelConfiguration) async throws -> GateCheck {
    guard configuration.extractionPrompt == .noteExtraction else {
      return GateCheck(
        name, passed: false,
        [
          "the extraction prompt is \(configuration.extractionPrompt.id), not \(Prompt.noteExtraction.id)"
        ])
    }
    let evaluation = Evaluation(fixtures: devFolder, configuration: configuration, runs: 1)
    let names = try evaluation.fixtureNames()
    var problems: [String] = []
    var passes = 0
    for name in names {
      let fixture = try evaluation.fixture(in: devFolder.appending(path: name))
      let gold = fixture.gold
      let duration = try Evaluation.durationMilliseconds(of: fixture.audio)
      let transcript = Evaluation.referenceSegments(gold.transcript, durationMilliseconds: duration)
      let input = EngineInput(
        noteID: Evaluation.noteID(forRecording: name), segments: [],
        durationMilliseconds: duration, mode: gold.mode, recordedAt: gold.recordedAt,
        timeZone: gold.recordingTimeZone, vocabulary: gold.vocabulary,
        eventTitle: gold.eventTitle ?? "")
      let language = TemplateLanguage(rawValue: gold.expectedLanguage.rawValue) ?? .english

      func written(with template: Template) async throws -> (
        requests: [Data], made: EngineResult, extracted: EngineResult
      ) {
        let transport = RecordingTransport()
        let openAI = OpenAIEngine(
          apiKey: "offline", configuration: configuration, transport: transport,
          retryPolicy: RetryPolicy(maxRetries: 0, baseDelay: .zero, jitter: { 0 }, sleep: { _ in }))
        let engine = StagedEngine(openAI)
        let extracted = try await engine.extractNote(from: transcript, input: input)
        let made = try await engine.addingSections(
          to: extracted, noteID: input.noteID,
          mode: gold.mode.known(durationMilliseconds: duration) ?? extracted.draft.mode,
          noteLanguage: .automatic, template: template)
        return (await transport.bodies, made, extracted)
      }

      let plain = try await written(with: .default(in: language))
      // A transcript without words is sent to no model (#123).
      let calls = transcript.hasWords ? 1 : 0
      guard plain.requests.count == calls, plain.made == plain.extracted else {
        problems.append(
          "\(name): Default sent \(plain.requests.count) requests, \(calls) expected")
        continue
      }
      for template in Template.builtIns(in: language) where !template.isDefault {
        let shaped = try await written(with: template)
        if shaped.requests.first != plain.requests.first {
          problems.append(
            "\(name), \(template.id.rawValue): the extraction request differs from Default's")
        } else if shaped.made.draft.with(sections: []) != plain.made.draft {
          problems.append(
            "\(name), \(template.id.rawValue): the Note differs from Default's beyond its sections")
        } else if shaped.requests.count != 2 * calls {
          problems.append(
            "\(name), \(template.id.rawValue): \(shaped.requests.count) requests, \(2 * calls) expected"
          )
        } else {
          passes += 1
        }
      }
    }
    let builtIns = Template.builtIns(in: .english).count - 1
    return GateCheck(
      name, passed: !names.isEmpty && problems.isEmpty,
      [
        "\(names.count) dev fixtures x \(builtIns) built-ins: \(passes) Notes whose extraction request is Default's byte for byte, and which differ from Default's Note only in their sections; Default sends no summary pass"
      ] + problems)
  }
}

/// Records every request body and answers as the Responses API would: a Note
/// with no Items for an extraction, one section for a summary pass.
private actor RecordingTransport: HTTPTransport {
  private(set) var bodies: [Data] = []

  func send(_ request: URLRequest, for noteID: UUID) async throws -> (Data, HTTPURLResponse) {
    let body = request.httpBody ?? Data()
    bodies.append(body)
    let format =
      ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])
      .flatMap { ($0["text"] as? [String: Any])?["format"] as? [String: Any] }
    let reply: [String: Any] =
      format?["name"] as? String == "sections"
      ? ["sections": [["heading": "Notes", "text": "- Discussed."]]]
      : ["title": "Note", "oneLiner": "What was said.", "mode": "memo", "items": [], "flags": []]
    let text = String(decoding: try JSONSerialization.data(withJSONObject: reply), as: UTF8.self)
    let envelope: [String: Any] = [
      "id": "resp_offline", "status": "completed",
      "output": [
        [
          "type": "message", "role": "assistant",
          "content": [["type": "output_text", "annotations": [], "text": text]],
        ]
      ],
      "usage": ["input_tokens": 1, "output_tokens": 1, "total_tokens": 2],
    ]
    guard
      let url = request.url,
      let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)
    else { throw URLError(.badURL) }
    return (try JSONSerialization.data(withJSONObject: envelope), response)
  }
}
