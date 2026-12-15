// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "WristKit",
  defaultLocalization: "en",
  platforms: [
    .iOS(.v27),
    .watchOS(.v27),
    .macOS(.v27),
  ],
  products: [
    .library(name: "NoteKit", targets: ["NoteKit"]),
    .library(name: "CaptureKit", targets: ["CaptureKit"]),
    .library(name: "TransferKit", targets: ["TransferKit"]),
    .library(name: "EngineKit", targets: ["EngineKit"]),
    .library(name: "DestinationKit", targets: ["DestinationKit"]),
    .library(name: "PipelineKit", targets: ["PipelineKit"]),
    .library(name: "DesignKit", targets: ["DesignKit"]),
  ],
  targets: [
    .target(
      name: "NoteKit",
      resources: [.process("WearerWords.xcstrings"), .process("BuiltInTemplates.xcstrings")]),
    .target(name: "CaptureKit", dependencies: ["NoteKit", "TransferKit"]),
    .target(name: "TransferKit", dependencies: ["NoteKit"]),
    .target(
      name: "EngineKit", dependencies: ["NoteKit"],
      resources: [.copy("Prompts"), .process("Disclosure.xcstrings")]),
    .target(
      name: "DestinationKit", dependencies: ["NoteKit"],
      resources: [.process("Destinations.xcstrings")]),
    .target(
      name: "PipelineKit",
      dependencies: ["NoteKit", "TransferKit", "EngineKit", "DestinationKit"],
      resources: [.process("Notifications.xcstrings")]
    ),
    // The design tokens and the views built only from them. The one module
    // that imports SwiftUI; no domain module depends on it.
    .target(
      name: "DesignKit", dependencies: ["NoteKit"], resources: [.process("DesignKit.xcstrings")]),
    .testTarget(name: "NoteKitTests", dependencies: ["NoteKit"]),
    .testTarget(name: "DesignKitTests", dependencies: ["DesignKit", "NoteKit"]),
    .target(
      name: "WristKitTestSupport", dependencies: ["CaptureKit", "EngineKit"],
      path: "Tests/WristKitTestSupport"
    ),
    .testTarget(
      name: "CaptureKitTests",
      dependencies: ["CaptureKit", "NoteKit", "TransferKit", "WristKitTestSupport"]
    ),
    .testTarget(
      name: "TransferKitTests",
      dependencies: ["TransferKit", "CaptureKit", "NoteKit", "WristKitTestSupport"]
    ),
    .testTarget(name: "EngineKitTests", dependencies: ["EngineKit", "WristKitTestSupport"]),
    .testTarget(name: "DestinationKitTests", dependencies: ["DestinationKit", "NoteKit"]),
    .testTarget(
      name: "PipelineKitTests",
      dependencies: [
        "PipelineKit", "NoteKit", "TransferKit", "EngineKit", "DestinationKit",
        "WristKitTestSupport",
      ]
    ),
  ],
  swiftLanguageModes: [.v6]
)
