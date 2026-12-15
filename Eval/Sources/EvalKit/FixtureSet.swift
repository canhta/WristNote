import Foundation

/// The two sets of fixtures under the fixtures root, one folder each.
/// `dev` is seen while building and tuning prompts, by any run and any worker.
/// `golden` is held out: it is only for comparing Engines, models or prompt
/// versions to make a decision (ADR-0008).
public enum FixtureSet: String, CaseIterable, Sendable {
  case dev
  case golden

  public func folder(in root: URL) -> URL {
    root.appending(path: rawValue, directoryHint: .isDirectory)
  }
}
