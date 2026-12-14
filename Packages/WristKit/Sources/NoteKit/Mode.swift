/// What kind of Recording it is, chosen at start or inferred afterwards (`auto`).
public enum Mode: String, CaseIterable, Codable, Hashable, Sendable {
  case memo
  case meeting
  case lecture
  case auto
}
