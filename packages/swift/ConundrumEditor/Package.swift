// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
  name: "ConundrumEditor",
  platforms: [
    .iOS(.v26),
    .macOS(.v26)
  ],
  products: [
    // The SwiftUI editor, drawn by Ghostty. Re-exports ConundrumEditorCore.
    .library(
      name: "ConundrumEditor",
      targets: ["ConundrumEditor"]
    ),
    // Buffer, input decoding, highlighting and rendering, with no UI or Ghostty dependency.
    .library(
      name: "ConundrumEditorCore",
      targets: ["ConundrumEditorCore"]
    )
  ],
  dependencies: [
    // Pre-built libghostty XCFramework + Swift views (TerminalSurfaceView, InMemoryTerminalSession).
    .package(
      url: "https://github.com/Lakr233/libghostty-spm.git",
      .upToNextMajor(from: "2.0.0")
    )
  ],
  targets: [
    .target(
      name: "ConundrumEditorCore"
    ),
    .target(
      name: "ConundrumEditor",
      dependencies: [
        "ConundrumEditorCore",
        .product(name: "GhosttyTerminal", package: "libghostty-spm")
      ]
    ),
    .testTarget(
      name: "ConundrumEditorCoreTests",
      dependencies: ["ConundrumEditorCore"]
    )
  ]
)
