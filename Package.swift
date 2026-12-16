// swift-tools-version:5.10
// Builds with the Command Line Tools only, no Xcode. Run tests with scripts/test.sh.
import PackageDescription
import Foundation

let clt = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
let flags = FileManager.default.fileExists(atPath: clt + "/Testing.framework") ? ["-F", clt] : []

let package = Package(
  name: "FliskControl",
  platforms: [.macOS(.v14)],
  targets: [
    .target(name: "TalkCore"),
    .target(name: "TalkMac", dependencies: ["TalkCore"]),
    .executableTarget(name: "FliskControl", dependencies: ["TalkCore", "TalkMac"]),
    .executableTarget(name: "TalkFixture"),
    .testTarget(name: "TalkCoreTests", dependencies: ["TalkCore"],
      swiftSettings: [.unsafeFlags(flags)], linkerSettings: [.unsafeFlags(flags)]),
  ]
)
