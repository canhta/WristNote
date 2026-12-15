import Foundation
import Testing

/// The Templates screens' words (`Apps/iOS/Templates.xcstrings`, and the
/// Watch's own table): every string the code asks for is in the table, in
/// English and Vietnamese, with the same placeholders, and no string is left
/// that nothing asks for.
@Suite struct TemplateStringsTests {
  static let root = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// The table's keys and what each says per language.
  static func catalog(_ path: String) throws -> [String: [String: String]] {
    let data = try Data(contentsOf: root.appending(path: path))
    let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    let strings = try #require(json["strings"] as? [String: [String: Any]])
    return try strings.mapValues { entry in
      let localizations = try #require(entry["localizations"] as? [String: [String: Any]])
      return try localizations.mapValues { localization in
        let unit = try #require(localization["stringUnit"] as? [String: String])
        #expect(unit["state"] == "translated")
        return try #require(unit["value"])
      }
    }
  }

  /// The string literals inside the arguments of every call of `marker` in
  /// `source`, an interpolation turned into `%`.
  static func literals(after marker: String, in source: String) -> [String] {
    let characters = Array(source)
    let marker = Array(marker)
    var found: [String] = []
    var index = 0
    while index + marker.count <= characters.count {
      guard Array(characters[index..<index + marker.count]) == marker else {
        index += 1
        continue
      }
      index += marker.count
      var depth = 1
      while index < characters.count, depth > 0 {
        switch characters[index] {
        case "(": depth += 1
        case ")": depth -= 1
        case "\"":
          var text = ""
          index += 1
          while index < characters.count, characters[index] != "\"" {
            if characters[index] == "\\", characters[index + 1] == "(" {
              var inner = 1
              index += 2
              while inner > 0 {
                if characters[index] == "(" { inner += 1 }
                if characters[index] == ")" { inner -= 1 }
                index += 1
              }
              text += "%"
            } else {
              text.append(characters[index])
              index += 1
            }
          }
          found.append(text)
        default: break
        }
        index += 1
      }
    }
    return found
  }

  static func sourceKeys(in directory: String, markers: [String]) throws -> Set<String> {
    let folder = root.appending(path: directory)
    var keys = Set<String>()
    for file in try FileManager.default.contentsOfDirectory(atPath: folder.path)
    where file.hasSuffix(".swift") {
      let source = try String(contentsOf: folder.appending(path: file), encoding: .utf8)
        .replacing(/Text\(\s+template:\s*/, with: "Text(template:")
      for marker in markers { keys.formUnion(literals(after: marker, in: source)) }
    }
    return keys
  }

  /// A key as the code writes it: every placeholder is `%`.
  static func normalised(_ key: String) -> String {
    key.replacingOccurrences(of: "%lld", with: "%").replacingOccurrences(of: "%@", with: "%")
  }

  @Test func theIPhonesTableCoversWhatTheCodeAsksForInBothLanguages() throws {
    let table = try Self.catalog("Apps/iOS/Templates.xcstrings")
    let asked = try Self.sourceKeys(
      in: "Apps/iOS", markers: ["Text(template:", "templateString("])
    let known = Dictionary(uniqueKeysWithValues: table.keys.map { (Self.normalised($0), $0) })

    #expect(asked.count > 40, "the scan found the call sites")
    #expect(asked.subtracting(known.keys).isEmpty, "missing: \(asked.subtracting(known.keys))")
    #expect(
      Set(known.keys).subtracting(asked).isEmpty, "unused: \(Set(known.keys).subtracting(asked))")
    for (key, languages) in table {
      #expect(Set(languages.keys) == ["en", "vi"], "\(key)")
      #expect(languages["en"] == key)
      #expect(languages["vi"]?.isEmpty == false)
      #expect(languages["vi"] != key, "\(key) is not translated")
      let placeholders = { (text: String) in
        text.matches(of: /%(lld|@)/).map { String($0.output.0) }
      }
      #expect(placeholders(languages["vi"] ?? "") == placeholders(key), "\(key)")
    }
  }

  @Test func theWatchesTableCoversWhatItsCodeAsksFor() throws {
    let table = try Self.catalog("Apps/Watch/Templates.xcstrings")
    let folder = Self.root.appending(path: "Apps/Watch")
    var asked = Set<String>()
    for file in try FileManager.default.contentsOfDirectory(atPath: folder.path)
    where file.hasSuffix(".swift") {
      let source = try String(contentsOf: folder.appending(path: file), encoding: .utf8)
      for match in source.matches(of: /Text\("([^"]*)", tableName: "Templates"\)/) {
        asked.insert(String(match.output.1).replacing(/\\\([^)]*\)/, with: "%"))
      }
    }

    #expect(asked == ["Template: %"])
    #expect(Set(table.keys.map(Self.normalised)) == asked)
    for (key, languages) in table {
      #expect(languages["en"] == key)
      #expect(languages["vi"]?.isEmpty == false && languages["vi"] != key)
    }
  }
}
