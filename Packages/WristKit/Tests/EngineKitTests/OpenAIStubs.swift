import Foundation
import NoteKit
import TestScratch

@testable import EngineKit

/// Records the delays the retry policy asked to wait instead of waiting.
actor SleepRecorder {
  private(set) var delays: [Duration] = []

  func sleep(_ delay: Duration) {
    delays.append(delay)
  }
}

enum EngineFixture {
  /// A small file standing in for the reassembled Recording audio.
  static func audioFile() throws -> URL {
    let url = TestScratch.path("engine.m4a")
    try Data("fake-aac-bytes".utf8).write(to: url)
    return url
  }

  /// Input whose Recording is one Segment held in `audio`.
  static func input(
    audio: URL, vocabulary: [String] = ["Lan", "Minh"], template: Template = .default(in: .english)
  ) -> EngineInput {
    input(
      segments: [
        SegmentAudio(id: 0, audio: audio, startMilliseconds: 0, durationMilliseconds: 21_000)
      ],
      vocabulary: vocabulary,
      template: template
    )
  }

  static func input(
    segments: [SegmentAudio],
    mode: Mode = .memo,
    vocabulary: [String] = ["Lan", "Minh"],
    marks: [MarkContext] = [],
    noteLanguage: NoteLanguage = .automatic,
    template: Template = .default(in: .english)
  ) -> EngineInput {
    EngineInput(
      noteID: UUID(),
      segments: segments,
      durationMilliseconds: segments.map { $0.startMilliseconds + $0.durationMilliseconds }.max()
        ?? 0,
      mode: mode,
      recordedAt: Date(timeIntervalSince1970: 1_797_213_600),  // 2026-12-14 09:00 +07:00, a Monday
      timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh") ?? .gmt,
      vocabulary: vocabulary,
      marks: marks,
      noteLanguage: noteLanguage,
      template: template
    )
  }
}

extension URLRequest {
  /// The body as text, for asserting on multipart form fields.
  var bodyText: String {
    String(decoding: httpBody ?? Data(), as: UTF8.self)
  }

  /// The JSON body as a dictionary.
  var jsonBody: [String: Any] {
    guard let data = httpBody,
      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else { return [:] }
    return object
  }

  /// The values of one multipart form field, in order.
  func formValues(_ name: String) -> [String] {
    bodyText.components(separatedBy: "name=\"\(name)\"\r\n\r\n").dropFirst().map {
      $0.components(separatedBy: "\r\n--").first ?? ""
    }
  }
}
