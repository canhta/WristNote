import Foundation
import Testing

/// Every String Catalog in the repository, one table per feature (#51): each
/// key says its words in English and Vietnamese with the same placeholders,
/// every string the code asks for is in its table, and no string is left that
/// nothing asks for.
@Suite struct StringCatalogTests {
  static let root = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// One compiled unit: the Swift sources that ask for strings and the tables
  /// that answer them. A table is read only by the unit whose folder holds it.
  struct Unit: CustomStringConvertible {
    let folder: String
    /// Tables whose keys are built in code, so the scan cannot see them asked
    /// for; `dynamicKeysResolve` covers them in the module's own tests.
    var dynamic: Set<String> = []
    var description: String { folder }
  }

  static let units: [Unit] = [
    Unit(folder: "Apps/iOS"),
    Unit(folder: "Apps/Watch"),
    Unit(folder: "Apps/Widgets"),
    Unit(folder: "Apps/Shared"),
    Unit(folder: "Apps/PhoneShared"),
    Unit(folder: "Apps/LiveActivity"),
    Unit(folder: "Packages/WristKit/Sources/NoteKit", dynamic: ["BuiltInTemplates"]),
    Unit(folder: "Packages/WristKit/Sources/CaptureKit"),
    Unit(folder: "Packages/WristKit/Sources/TransferKit"),
    Unit(folder: "Packages/WristKit/Sources/DestinationKit"),
    Unit(folder: "Packages/WristKit/Sources/EngineKit", dynamic: ["Disclosure"]),
    Unit(folder: "Packages/WristKit/Sources/PipelineKit"),
    Unit(folder: "Packages/WristKit/Sources/DesignKit"),
  ]

  /// Words that read the same in both languages.
  static let sameInBothLanguages: Set<String> = [
    "1:1", "OpenAI", "WristNote", "AI", "Apple Intelligence", "%@", "%@ %@", "%@\n%@",
    "%@ · %@", "English", "Tiếng Việt", "Webhook",
  ]

  struct Entry {
    let key: String
    /// Per language, the text of each plural category (`""` for no variation).
    let texts: [String: [String: String]]
    let states: [String]
    let shouldTranslate: Bool
  }

  struct Catalog {
    let path: String
    let table: String
    let entries: [Entry]
  }

  static func catalogs(in folder: String) throws -> [Catalog] {
    let directory = root.appending(path: folder)
    guard
      let walker = FileManager.default.enumerator(
        at: directory, includingPropertiesForKeys: nil)
    else { return [] }
    var found: [Catalog] = []
    for case let url as URL in walker where url.pathExtension == "xcstrings" {
      found.append(try catalog(at: url))
    }
    return found.sorted { $0.path < $1.path }
  }

  static func catalog(at url: URL) throws -> Catalog {
    let json = try #require(
      try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    #expect(json["sourceLanguage"] as? String == "en", "\(url.lastPathComponent)")
    let strings = try #require(json["strings"] as? [String: [String: Any]])
    let entries = try strings.map { key, value -> Entry in
      var texts: [String: [String: String]] = [:]
      var states: [String] = []
      let localizations = value["localizations"] as? [String: [String: Any]] ?? [:]
      for (language, localization) in localizations {
        if let unit = localization["stringUnit"] as? [String: String] {
          texts[language] = ["": unit["value"] ?? ""]
          states.append(unit["state"] ?? "")
        } else if let plural = (localization["variations"] as? [String: Any])?["plural"]
          as? [String: [String: [String: String]]]
        {
          texts[language] = plural.compactMapValues { $0["stringUnit"]?["value"] }
          states += plural.compactMap { $0.value["stringUnit"]?["state"] }
        }
      }
      return Entry(
        key: key, texts: texts, states: states,
        shouldTranslate: value["shouldTranslate"] as? Bool ?? true)
    }
    return Catalog(
      path: url.path.replacing(root.path + "/", with: ""),
      table: url.deletingPathExtension().lastPathComponent, entries: entries)
  }

  /// The placeholders in a text, in order.
  static func placeholders(_ text: String) -> [String] {
    text.matches(of: /%(\d+\$)?(lld|@|\.?\d*f|d)/).map { String($0.output.0) }
  }

  /// A key as the code writes it: every placeholder is `%`.
  static func normalised(_ key: String) -> String {
    key.replacing(/%(\d+\$)?(lld|@|\.?\d*f|d)/, with: "%")
  }

  // MARK: - The tables

  @Test func everyTableSaysEveryKeyInBothLanguages() throws {
    var tables = 0
    var keys = 0
    for unit in Self.units {
      for catalog in try Self.catalogs(in: unit.folder) {
        tables += 1
        for entry in catalog.entries {
          keys += 1
          let name = "\(catalog.path): \(entry.key)"
          guard entry.shouldTranslate else { continue }
          #expect(Set(entry.texts.keys) == ["en", "vi"], "\(name) needs en and vi")
          #expect(entry.states.allSatisfy { $0 == "translated" }, "\(name) is not translated")
          let hasPlural = entry.texts.values.contains { Set($0.keys) != [""] }
          for (language, variants) in entry.texts {
            let required: Set<String> =
              hasPlural ? (language == "en" ? ["one", "other"] : ["other"]) : [""]
            #expect(Set(variants.keys) == required, "\(name) has the wrong plurals in \(language)")
            for text in variants.values {
              #expect(!text.isEmpty, "\(name) is empty in \(language)")
              if entry.key.contains("%") || hasPlural {
                #expect(
                  Self.placeholders(text).sorted() == Self.placeholders(entry.key).sorted(),
                  "\(name) changes the placeholders in \(language)")
              }
            }
          }
          let english = entry.texts["en"]?["other"] ?? entry.texts["en"]?[""]
          let vietnamese = entry.texts["vi"]?["other"] ?? entry.texts["vi"]?[""]
          if entry.key.firstMatch(of: /^[a-z]+(\.[A-Za-z0-9-]+)+$/) == nil,
            catalog.table != "InfoPlist"
          {
            #expect(english == entry.key, "\(name): the English is the key")
          }
          if !Self.sameInBothLanguages.contains(english ?? "") {
            #expect(english != vietnamese, "\(name) is not translated")
          }
        }
      }
    }
    #expect(tables >= 12, "found \(tables) tables")
    #expect(keys > 400, "found \(keys) keys")
  }

  // MARK: - What the code asks for

  /// A marker in Swift source, and the table a call of it reads when the call
  /// names none.
  static let markers: [(marker: String, table: String)] = [
    ("Text(", "Localizable"), ("Button(", "Localizable"), ("Label(", "Localizable"),
    ("Toggle(", "Localizable"), ("Picker(", "Localizable"), ("Section(", "Localizable"),
    ("TextField(", "Localizable"), ("SecureField(", "Localizable"),
    ("LabeledContent(", "Localizable"), ("ContentUnavailableView(", "Localizable"),
    ("Menu(", "Localizable"), ("Link(", "Localizable"), ("NavigationLink(", "Localizable"),
    ("ProblemLabel(", "Localizable"), (".navigationTitle(", "Localizable"),
    (".accessibilityLabel(", "Localizable"), (".accessibilityHint(", "Localizable"),
    (".accessibilityValue(", "Localizable"), (".confirmationDialog(", "Localizable"),
    (".alert(", "Localizable"), (".badge(", "Localizable"), (".displayName(", "Localizable"),
    (".description(", "Localizable"), (".configurationDisplayName(", "Localizable"),
    (".widgetLabel(", "Localizable"), ("ControlWidgetToggle(", "Localizable"),
    ("LocalizedStringKey(", "Localizable"), ("LocalizedStringResource(", "Localizable"),
    ("String(localized:", "Localizable"), ("AttributedString(localized:", "Localizable"),
    ("templateString(", "Templates"),
    ("IntentDescription(", "Localizable"), ("localized(", "Localizable"),
  ]

  /// One literal that the code asks a table for.
  struct Asked: Hashable {
    let key: String
    let table: String
  }

  /// The first argument of every call of every marker in `source`, when it is
  /// a string literal, an interpolation turned into `%`.
  static func asked(in source: String) -> Set<Asked> {
    let characters = Array(source)
    var found = Set<Asked>()
    for (marker, defaultTable) in markers {
      let marker = Array(marker)
      var index = 0
      while index + marker.count <= characters.count {
        guard Array(characters[index..<index + marker.count]) == marker else {
          index += 1
          continue
        }
        if marker.first?.isLetter == true, index > 0,
          characters[index - 1].isLetter || characters[index - 1].isNumber
            || characters[index - 1] == "_"
        {
          index += 1
          continue
        }
        index += marker.count
        let (arguments, _) = callArguments(in: characters, from: index)
        let table =
          table(in: arguments)
          ?? (arguments.drop { $0.isWhitespace }.hasPrefix("template:")
            ? "Templates" : defaultTable)
        if let literal = firstLiteral(of: arguments) {
          found.insert(Asked(key: literal, table: table))
        }
        for literal in choices(in: arguments) {
          found.insert(Asked(key: literal, table: table))
        }
      }
    }
    return found
  }

  /// The text between the parentheses of a call whose `(` was just read, and
  /// the index after its `)`.
  static func callArguments(in characters: [Character], from start: Int) -> (String, Int) {
    var depth = 1
    var index = start
    var inString = false
    while index < characters.count {
      let character = characters[index]
      if inString {
        if character == "\\" {
          index += 2
          continue
        }
        if character == "\"" { inString = false }
      } else {
        switch character {
        case "\"": inString = true
        case "(": depth += 1
        case ")":
          depth -= 1
          if depth == 0 { return (String(characters[start..<index]), index + 1) }
        default: break
        }
      }
      index += 1
    }
    return (String(characters[start...]), characters.count)
  }

  /// The literals of a ternary written straight in the arguments, not inside a
  /// call nested in them (that call has its own table).
  static func choices(in arguments: String) -> [String] {
    var found: [String] = []
    var depth = 0
    var inFirstArgument = true
    var inString = false
    let characters = Array(arguments)
    var index = 0
    while index < characters.count {
      let character = characters[index]
      if inString {
        if character == "\\" { index += 1 } else if character == "\"" { inString = false }
      } else {
        switch character {
        case "\"": inString = true
        case "(": depth += 1
        case ")": depth -= 1
        case "," where depth == 0: inFirstArgument = false
        case "?" where depth == 0 && inFirstArgument:
          let rest = String(characters[(index + 1)...])
          if let match = rest.firstMatch(of: /^\s*"([^"\\]*)"\s*:\s*"([^"\\]*)"/) {
            found += [String(match.output.1), String(match.output.2)]
          }
        default: break
        }
      }
      index += 1
    }
    return found
  }

  static func firstLiteral(of arguments: String) -> String? {
    var text = Substring(arguments).drop { $0.isWhitespace }
    if let label = text.firstMatch(of: /^(template|localized):\s*/) {
      text = text.dropFirst(label.output.0.count)
    }
    guard text.first == "\"" else { return nil }
    let characters = Array(text)
    if characters.starts(with: Array("\"\"\"")) {
      return multiline(characters)
    }
    var result = ""
    var index = 1
    while index < characters.count, characters[index] != "\"" {
      if characters[index] == "\\", characters[index + 1] == "(" {
        index = endOfInterpolation(characters, from: index + 2)
        result += "%"
      } else if characters[index] == "\\" {
        result.append(unescaped(characters[index + 1]))
        index += 2
      } else {
        result.append(characters[index])
        index += 1
      }
    }
    return result
  }

  static func unescaped(_ character: Character) -> Character {
    switch character {
    case "n": "\n"
    case "t": "\t"
    default: character
    }
  }

  static func endOfInterpolation(_ characters: [Character], from start: Int) -> Int {
    var depth = 1
    var index = start
    while index < characters.count, depth > 0 {
      if characters[index] == "(" { depth += 1 }
      if characters[index] == ")" { depth -= 1 }
      index += 1
    }
    return index
  }

  /// A `"""` literal: lines indented like the closing delimiter, a trailing
  /// backslash joining a line to the next.
  static func multiline(_ characters: [Character]) -> String? {
    let body = String(characters.dropFirst(3))
    guard let close = body.range(of: "\"\"\"") else { return nil }
    var lines = String(body[..<close.lowerBound]).split(
      separator: "\n", omittingEmptySubsequences: false
    ).map(String.init)
    guard lines.count >= 2 else { return nil }
    lines.removeFirst()
    let indent = lines.removeLast().count
    let stripped = lines.map { $0.count >= indent ? String($0.dropFirst(indent)) : $0 }
    var result = ""
    for (offset, line) in stripped.enumerated() {
      var line = line.replacing(/\\\(.*?\)/, with: "%")
      let joins = line.hasSuffix("\\")
      if joins { line.removeLast() }
      result += line
      if !joins && offset < stripped.count - 1 { result += "\n" }
    }
    return result
  }

  static func table(in arguments: String) -> String? {
    arguments.firstMatch(of: /(?:tableName|table):\s*"([^"]+)"/).map { String($0.output.1) }
  }

  /// Every string literal in `source`, an interpolation turned into `%`: a key
  /// is in use when some literal says it, wherever the code keeps it.
  static func literals(in source: String) -> Set<String> {
    let characters = Array(source)
    var found = Set<String>()
    var index = 0
    while index < characters.count {
      if characters[index] == "\"" {
        let start = index
        if characters[index...].starts(with: Array("\"\"\"")) {
          index += 3
          while index < characters.count, !characters[index...].starts(with: Array("\"\"\"")) {
            index += characters[index] == "\\" ? 2 : 1
          }
          index += 3
        } else {
          index += 1
          while index < characters.count, characters[index] != "\"" {
            if characters[index] == "\\", index + 1 < characters.count, characters[index + 1] == "("
            {
              let end = endOfInterpolation(characters, from: index + 2)
              found.formUnion(
                literals(in: String(characters[(index + 2)..<max(end - 1, index + 2)])))
              index = end
            } else {
              index += characters[index] == "\\" ? 2 : 1
            }
          }
          index += 1
        }
        if index <= characters.count,
          let literal = firstLiteral(of: String(characters[start..<min(index, characters.count)]))
        {
          found.insert(literal)
        }
      } else {
        index += 1
      }
    }
    return found
  }

  static func sourceFiles(in folder: String) throws -> [URL] {
    guard
      let walker = FileManager.default.enumerator(
        at: root.appending(path: folder), includingPropertiesForKeys: nil)
    else { return [] }
    return walker.compactMap { $0 as? URL }.filter {
      $0.pathExtension == "swift" && !$0.pathComponents.contains("Debug")
    }
  }

  @Test func theCodeAsksOnlyForStringsItsTablesHold() throws {
    var calls = 0
    for unit in Self.units {
      var held: [String: Set<String>] = [:]
      for catalog in try Self.catalogs(in: unit.folder) {
        held[catalog.table, default: []].formUnion(catalog.entries.map { Self.normalised($0.key) })
      }
      var asked = Set<Asked>()
      var literals = Set<String>()
      for file in try Self.sourceFiles(in: unit.folder) {
        let source = try String(contentsOf: file, encoding: .utf8)
        asked.formUnion(Self.asked(in: source))
        literals.formUnion(Self.literals(in: source))
      }
      calls += asked.count
      let missing = asked.filter { !(held[$0.table]?.contains(Self.normalised($0.key)) ?? false) }
      #expect(
        missing.isEmpty,
        "\(unit): not in a table: \(missing.map { "\($0.table): \($0.key)" }.sorted())")
      let unused = held.flatMap { table, keys in
        keys.filter { key in
          !unit.dynamic.contains(table) && table != "InfoPlist"
            && !literals.contains { Self.normalised($0) == key }
        }.map { "\(table): \($0)" }
      }
      #expect(unused.isEmpty, "\(unit): nothing asks for \(unused.sorted())")
    }
    #expect(calls > 300, "the scan found \(calls) calls")
  }

  // MARK: - Permission strings

  @Test func everyPermissionStringIsTranslated() throws {
    for (app, plist) in [("Apps/iOS", "Info.plist"), ("Apps/Watch", "Info.plist")] {
      let info = try #require(
        try PropertyListSerialization.propertyList(
          from: Data(contentsOf: Self.root.appending(path: "\(app)/\(plist)")), format: nil)
          as? [String: Any])
      let purposes = info.keys.filter { $0.hasSuffix("UsageDescription") }.sorted()
      let table = try Self.catalog(
        at: Self.root.appending(path: "\(app)/InfoPlist.xcstrings"))
      #expect(!purposes.isEmpty)
      #expect(Set(table.entries.map(\.key)) == Set(purposes), "\(app)")
      for entry in table.entries {
        #expect(entry.texts["en"]?[""] == info[entry.key] as? String, "\(app): \(entry.key)")
        #expect(entry.texts["vi"]?[""]?.isEmpty == false, "\(app): \(entry.key)")
      }
    }
  }
}
