import Foundation
import Testing

@testable import DestinationKit

@Suite struct DestinationIDTests {
  @Test func aDestinationIDIsStoredAsItsPlainName() throws {
    let data = try JSONEncoder().encode(DestinationID("reminders"))
    #expect(String(decoding: data, as: UTF8.self) == "\"reminders\"")
    #expect(try JSONDecoder().decode(DestinationID.self, from: data) == DestinationID("reminders"))
  }
}
