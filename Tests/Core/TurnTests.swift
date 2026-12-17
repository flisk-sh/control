import Foundation
import TalkCore

@MainActor func turnTests() async {
  func rest(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
  await test("a pause ends the request, once, with all the words") {
    var got: [String] = []
    let t = Turn(pause: 0.3, patience: 5, done: { got.append($0) }, quiet: { got.append("quiet") })
    t.heard("click"); await rest(0.15); t.heard("click save"); await rest(0.15)
    expect(got.isEmpty, "it did not wait for the pause")
    await rest(0.6); expect(got == ["click save"], "\(got)")
  }
  await test("a complete simple command does not wait for the long pause") {
    var got: [String] = []
    let t = Turn(pause: 5, quick: 0.1, patience: 5, done: { got.append($0) }, quiet: {})
    t.heard("Scroll down."); await rest(0.4); equal(got, ["Scroll down."])
    expect(!isWholeCommand("click send"), "click send may go on")
  }
  await test("silence is noticed") {
    var quiet = 0
    let t = Turn(pause: 0.1, patience: 0.2, done: { _ in quiet = 99 }, quiet: { quiet += 1 })
    t.heard("  "); await rest(0.5); expect(quiet == 1, "\(quiet)")
  }
  await test("the reason for not hearing is kept") {
    func why(_ d: String, _ c: Int, _ m: String) -> Deaf { Deaf.why(NSError(domain: d, code: c, userInfo: [NSLocalizedDescriptionKey: m])) }
    expect(why("kLSRErrorDomain", 201, "Siri and Dictation are disabled") == .dictationOff, "dictation")
    expect(why("kAFAssistantErrorDomain", 1110, "No speech detected") == .quiet, "no speech")
    expect(why("x", 7, "No space left") == .failed("No space left"), "other")
  }
}
