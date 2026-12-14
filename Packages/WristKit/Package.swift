// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "WristKit",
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
  ],
  targets: [
    .target(name: "NoteKit"),
    .target(name: "CaptureKit", dependencies: ["NoteKit"]),
    .target(name: "TransferKit"),
    .target(name: "EngineKit"),
    .target(name: "DestinationKit"),
    .testTarget(name: "NoteKitTests", dependencies: ["NoteKit"]),
    .testTarget(name: "CaptureKitTests", dependencies: ["CaptureKit", "NoteKit"]),
    .testTarget(name: "TransferKitTests", dependencies: ["TransferKit"]),
    .testTarget(name: "EngineKitTests", dependencies: ["EngineKit"]),
    .testTarget(name: "DestinationKitTests", dependencies: ["DestinationKit"]),
  ],
  swiftLanguageModes: [.v6]
)
