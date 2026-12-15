import Foundation
import NoteKit
import Observation
import TransferKit

/// The Template names the iPhone last sent, to show under the Mode while a
/// Recording is open. The Watch never edits or resolves Templates: the iPhone
/// chooses, and writes the Note with the Template it resolves then (ADR-0012).
@MainActor @Observable
final class WatchTemplates {
  private(set) var names: WatchTemplateNames?

  func apply(_ names: WatchTemplateNames) {
    guard names != self.names else { return }
    self.names = names
  }

  /// The name of the Template a Recording in `mode` that began at `date` is
  /// most likely written with; nil until the iPhone has said.
  func name(for mode: Mode, at date: Date) -> String? {
    names?.name(for: mode, at: date)
  }
}
