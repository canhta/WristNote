#if DEBUG
  import Foundation
  import NoteKit
  import os

  /// Debug launch argument for a physical iPhone, where the simulator ignores
  /// file protection: logs the protection class of the Note store, received
  /// Chunks and Recording audio (file names only, never content).
  /// `-reportFileProtection`, then read the "ProtectionReport" log lines.
  enum ProtectionReport {
    static let launchArgument = "-reportFileProtection"

    static func run() {
      let logger = Logger(category: "ProtectionReport")
      do {
        for folder in [
          try PhoneStorage.store(), try PhoneStorage.chunks(), try PhoneStorage.audio(),
          try PhoneStorage.uploads(), try PhoneStorage.replies(),
        ] {
          let urls =
            [folder]
            + (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
              .allObjects.compactMap { $0 as? URL } ?? [])
          for url in urls {
            let attributes = try FileManager.default.attributesOfItem(
              atPath: url.path(percentEncoded: false))
            let protection = (attributes[.protectionKey] as? FileProtectionType)?.rawValue ?? "none"
            logger.info(
              "\(url.lastPathComponent, privacy: .public): \(protection, privacy: .public)")
          }
        }
      } catch {
        logger.error("Protection report failed: \(error)")
      }
    }
  }
#endif
