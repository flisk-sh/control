// A test runner in a few lines: XCTest and swift-testing are not there without Xcode or SwiftPM.
// Each *Tests.swift file holds one `func somethingTests() async` that calls test(...). List it here.
import Foundation
import TalkCore

await typesTests()
await instantTests()
await gateTests()
await loopTests()
await browserTests()
await brainTests()
await hearingTests()
await claudeLoginTests()
await remoteTests()

print(failed == 0 ? "\(passed) tests passed" : "\(failed) FAILED, \(passed) passed")
exit(failed == 0 ? 0 : 1)
