import Foundation
import Testing

@testable import NoteKit

/// What a complication tap carries to the Watch app, and how the app reads it back.
@Suite struct StartRequestTests {
  @Test(arguments: Mode.allCases)
  func everyModeSurvivesTheRoundTripThroughItsURL(mode: Mode) {
    let url = StartRequest(mode: mode).url
    #expect(StartRequest(url: url)?.mode == mode)
  }

  @Test func theURLNamesTheAppSchemeAndTheMode() {
    let url = StartRequest(mode: .meeting).url
    #expect(url.absoluteString == "wristnote://record?mode=meeting")
  }

  @Test func aLinkWithoutAModeStartsAnAutoRecording() {
    #expect(StartRequest(url: URL(string: "wristnote://record")!)?.mode == .auto)
  }

  @Test(arguments: [
    "https://example.com/record?mode=memo",
    "wristnote://delete?mode=memo",
    "wristnote://record?mode=podcast",
  ])
  func linksThatAreNotAStartAreIgnored(link: String) {
    #expect(StartRequest(url: URL(string: link)!) == nil)
  }
}
