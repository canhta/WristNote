import Foundation
import Testing

@testable import NoteKit

@Suite struct AudioRetentionTests {
  static let processedAt = Date(timeIntervalSince1970: 1_800_000_000)
  static let day: TimeInterval = 24 * 60 * 60

  @Test func theDefaultIsSevenDays() throws {
    let defaults = try #require(UserDefaults(suiteName: "AudioRetentionTests-\(UUID())"))
    #expect(AudioRetention.stored(in: defaults) == .sevenDays)
  }

  @Test func theChoiceSurvivesInTheDefaults() throws {
    let defaults = try #require(UserDefaults(suiteName: "AudioRetentionTests-\(UUID())"))
    for choice in AudioRetention.allCases {
      choice.store(in: defaults)
      #expect(AudioRetention.stored(in: defaults) == choice)
    }
  }

  @Test func deleteAfterProcessingExpiresAtOnce() {
    #expect(
      AudioRetention.deleteAfterProcessing.isExpired(
        processedAt: Self.processedAt, now: Self.processedAt))
  }

  @Test func sevenDaysExpireOnTheSeventhDay() {
    let retention = AudioRetention.sevenDays
    let almost = Self.processedAt.addingTimeInterval(7 * Self.day - 1)
    #expect(!retention.isExpired(processedAt: Self.processedAt, now: almost))
    let due = Self.processedAt.addingTimeInterval(7 * Self.day)
    #expect(retention.isExpired(processedAt: Self.processedAt, now: due))
  }

  @Test func keepNeverExpires() {
    let farFuture = Self.processedAt.addingTimeInterval(10_000 * Self.day)
    #expect(!AudioRetention.keep.isExpired(processedAt: Self.processedAt, now: farFuture))
  }
}
