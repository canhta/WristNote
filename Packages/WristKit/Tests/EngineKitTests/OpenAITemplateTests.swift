import Foundation
import NoteKit
import Testing
import WristKitTestSupport

@testable import EngineKit

/// The OpenAI Engine and Templates (ADR-0012): no Engine writes with a
/// Template yet (#102), so the Note is extracted with `note-extraction.v3`
/// whatever Template the pipeline resolved, and the model never sees it.
@Suite struct OpenAITemplateTests {
  let standUp = Template(
    id: TemplateID("custom.team"), name: "Team stand-up",
    instructions: "Keep it to one line per person.",
    sections: [
      TemplateSection(heading: "Done", focus: "What people finished."),
      TemplateSection(heading: "Blockers"),
    ])

  func promptFile(_ name: String) throws -> String {
    let prompts = URL(filePath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Sources/EngineKit/Prompts")
    return try String(contentsOf: prompts.appending(path: name), encoding: .utf8)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }

  @Test func aTemplateNeverReachesTheModelAndNoSectionsAreAskedFor() async throws {
    let transport = StubTransport([
      OpenAIReply.transcription("Send Lan the revised deck by Friday."),
      OpenAIReply.extraction(OpenAIReply.memoNote),
    ])
    let input = EngineFixture.input(audio: try EngineFixture.audioFile(), template: standUp)
    let result = try await OpenAIEngine(
      apiKey: "sk-test-not-a-real-key", configuration: .current, transport: transport
    ).makeNote(from: input)

    let extraction = try #require(await transport.requests.last)
    #expect(ModelConfiguration.current.extractionPrompt == .noteExtraction)
    #expect(
      extraction.jsonBody["instructions"] as? String == (try promptFile("note-extraction.v3.txt")))
    #expect((extraction.jsonBody["input"] as? String)?.contains("one line per person") == false)
    let schema = try #require(
      ((extraction.jsonBody["text"] as? [String: Any])?["format"] as? [String: Any])?["schema"]
        as? [String: Any])
    #expect((schema["required"] as? [String])?.contains("sections") == false)
    #expect(result.draft.sections.isEmpty)
  }

  @Test func aDraftWithoutSectionsIsStoredWithoutTheKey() throws {
    let draft = NoteDraft(title: "T", oneLiner: "O", mode: .memo, items: [], segments: [])
    let json = String(decoding: try JSONEncoder().encode(draft), as: UTF8.self)
    #expect(!json.contains("sections"))
    #expect(try JSONDecoder().decode(NoteDraft.self, from: Data(json.utf8)) == draft)
    let sectioned = NoteDraft(
      title: "T", oneLiner: "O", mode: .memo, items: [], segments: [],
      sections: [NoteSection(heading: "H", text: "- t")])
    #expect(
      try JSONDecoder().decode(NoteDraft.self, from: JSONEncoder().encode(sectioned)) == sectioned)
  }
}
