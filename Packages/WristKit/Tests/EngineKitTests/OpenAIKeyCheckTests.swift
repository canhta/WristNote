import EngineKit
import Foundation
import Testing
import WristKitTestSupport

@Suite struct OpenAIKeyCheckTests {
  private static let key = "sk-test-not-a-real-key"

  @Test func asksForTheModelsWithTheKey() async {
    let transport = StubTransport([.response(status: 200, body: #"{"object":"list","data":[]}"#)])

    let verdict = await OpenAIKeyCheck(transport: transport).check("  \(Self.key)\n")

    #expect(verdict == .accepted)
    let request = await transport.requests.first
    #expect(request?.httpMethod == "GET")
    #expect(request?.url?.absoluteString == "https://api.openai.com/v1/models")
    #expect(request?.value(forHTTPHeaderField: "Authorization") == "Bearer \(Self.key)")
  }

  @Test func aKeyOpenAIRefusesIsRefused() async {
    let transport = StubTransport([OpenAIReply.error(status: 401, code: "invalid_api_key")])

    #expect(await OpenAIKeyCheck(transport: transport).check(Self.key) == .refused)
  }

  @Test(arguments: [
    StubTransport.Reply.networkFailure,
    OpenAIReply.error(status: 429, code: "insufficient_quota"),
    OpenAIReply.error(status: 503, code: nil),
  ])
  func anythingElseLeavesTheKeyUnknown(_ reply: StubTransport.Reply) async {
    let transport = StubTransport([reply])

    #expect(await OpenAIKeyCheck(transport: transport).check(Self.key) == .unknown)
  }
}
