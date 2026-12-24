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
    .library(name: "SpeakerKit", targets: ["SpeakerKit"]),
    .library(name: "DesignKit", targets: ["DesignKit"]),
    .library(name: "TestScratch", targets: ["TestScratch"]),
  ],
  dependencies: [
    // Only its diarizer; the traits leave out text-to-speech and the prebuilt
    // text normalizer (ADR-0014).
    .package(
      url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.18.8",
      traits: ["Diarizer"])
  ],
  targets: [
    .target(
      name: "NoteKit",
      resources: [.process("WearerWords.xcstrings"), .process("BuiltInTemplates.xcstrings")]),
    .target(
      name: "CaptureKit", dependencies: ["NoteKit", "TransferKit"],
      resources: [.process("Recording.xcstrings")]),
    .target(
      name: "TransferKit", dependencies: ["NoteKit"], resources: [.process("WatchNotes.xcstrings")]),
    .target(
      name: "EngineKit", dependencies: ["NoteKit"],
      resources: [
        .copy("Prompts"), .process("Disclosure.xcstrings"), .process("EngineBlock.xcstrings"),
      ]),
    .target(
      name: "DestinationKit", dependencies: ["NoteKit"],
      resources: [.process("Destinations.xcstrings")]),
    .target(
      name: "PipelineKit",
      dependencies: ["NoteKit", "TransferKit", "EngineKit", "DestinationKit"],
      resources: [.process("Notifications.xcstrings")]
    ),
    // The one adapter for telling voices apart, and its models. The iPhone and
    // Eval link it; the Watch never does.
    .target(
      name: "SpeakerKit",
      dependencies: [
        "PipelineKit",
        .product(
          name: "FluidAudio", package: "FluidAudio", condition: .when(platforms: [.iOS, .macOS])),
      ],
      resources: [.copy("Models")]),
    // The design tokens and the views built only from them. The one module
    // that imports SwiftUI; no domain module depends on it.
    .target(
      name: "DesignKit", dependencies: ["NoteKit"], resources: [.process("DesignKit.xcstrings")]),
    .testTarget(name: "NoteKitTests", dependencies: ["NoteKit", "TestScratch"]),
    .testTarget(
      name: "SpeakerKitTests", dependencies: ["SpeakerKit", "PipelineKit", "TestScratch"]),
    .testTarget(name: "DesignKitTests", dependencies: ["DesignKit", "NoteKit"]),
    .target(name: "TestScratch", path: "Tests/TestScratch"),
    .target(
      name: "WristKitTestSupport",
      dependencies: ["CaptureKit", "TransferKit", "EngineKit", "DestinationKit"],
      path: "Tests/WristKitTestSupport"
    ),
    .testTarget(
      name: "CaptureKitTests",
      dependencies: ["CaptureKit", "NoteKit", "TransferKit", "WristKitTestSupport", "TestScratch"]
    ),
    .testTarget(
      name: "TransferKitTests",
      dependencies: ["TransferKit", "CaptureKit", "NoteKit", "WristKitTestSupport", "TestScratch"]
    ),
    .testTarget(
      name: "EngineKitTests", dependencies: ["EngineKit", "WristKitTestSupport", "TestScratch"]),
    .testTarget(
      name: "DestinationKitTests",
      dependencies: ["DestinationKit", "NoteKit", "WristKitTestSupport"]),
    .testTarget(
      name: "PipelineKitTests",
      dependencies: [
        "PipelineKit", "NoteKit", "CaptureKit", "TransferKit", "EngineKit", "DestinationKit",
        "WristKitTestSupport", "TestScratch",
      ]
    ),
  ],
  swiftLanguageModes: [.v6]
)
