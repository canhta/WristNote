// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "Eval",
  platforms: [.macOS(.v27)],
  dependencies: [
    .package(path: "../Packages/WristKit")
  ],
  targets: [
    .target(
      name: "EvalKit",
      dependencies: [
        .product(name: "EngineKit", package: "WristKit"),
        .product(name: "NoteKit", package: "WristKit"),
        .product(name: "PipelineKit", package: "WristKit"),
        .product(name: "SpeakerKit", package: "WristKit"),
      ],
      resources: [.copy("Prompts"), .copy("Calibration")]
    ),
    .executableTarget(
      name: "eval",
      dependencies: [
        "EvalKit",
        .product(name: "EngineKit", package: "WristKit"),
      ]
    ),
    .testTarget(
      name: "EvalKitTests",
      dependencies: [
        "EvalKit",
        .product(name: "EngineKit", package: "WristKit"),
        .product(name: "NoteKit", package: "WristKit"),
        .product(name: "TestScratch", package: "WristKit"),
      ]
    ),
  ],
  swiftLanguageModes: [.v6]
)
