import Foundation

/// What a command leaves under Eval/Results: a JSON record and a Markdown
/// report of the same numbers, side by side under one name.
public protocol ResultRecord: Encodable {
  /// The file name of both, without an extension.
  var baseName: String { get }
  var markdown: String { get }
  /// Where the files go under `results`: `results` itself unless the record
  /// says otherwise.
  func folder(under results: URL) -> URL
}

extension ResultRecord {
  public func folder(under results: URL) -> URL { results }

  /// `date` as a file name spells it: `20261214T020000Z`.
  static func stamp(_ date: Date) -> String {
    let format = Date.ISO8601FormatStyle(timeZone: .gmt)
      .year().month().day().time(includingFractionalSeconds: false)
      .dateSeparator(.omitted).timeSeparator(.omitted)
    return "\(date.formatted(format))Z"
  }

  /// Writes both files into `folder(under:)`, creating it, and returns the
  /// JSON file.
  @discardableResult
  public func write(under results: URL) throws -> URL {
    let folder = folder(under: results)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let file = folder.appending(path: "\(baseName).json")
    try encoder.encode(self).write(to: file, options: .atomic)
    try Data(markdown.utf8).write(to: folder.appending(path: "\(baseName).md"), options: .atomic)
    return file
  }
}
