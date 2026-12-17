// Voice check: a spoken sentence goes through the app's own listening code, Flisk speech to text, the planner the app uses
// and the safety gate. The Mac is fake, so nothing on screen is touched. Run with scripts/voice-test.sh.
// It needs the internet and the Claude you are signed in to (or --flisk for the free AI), so it is not part of check.sh.
import Foundation
import TalkCore

/// A Mac with Chrome on it. It only remembers what it was told to do.
final class FakeMac: ScreenReader, ActionRunner, @unchecked Sendable {
  private let lock = NSLock()
  private var front = "Finder", page = "Desktop"
  private(set) var done: [Action] = []

  func read() async throws -> Screen {
    lock.withLock {
      Screen(app: front, bundleID: front == "Finder" ? "com.apple.finder" : "com.google.Chrome", window: page,
             elements: front == "Finder" ? [] : [Element(id: 1, role: "field", label: "Address and search bar", focused: true)])
    }
  }
  func run(_ action: Action, on screen: Screen) async throws {
    lock.withLock {
      done.append(action)
      switch action {
      case .open(let name) where name.lowercased().contains("chrome"): front = "Google Chrome"; page = "New Tab"
      case .press("cmd+t"): page = "New Tab"
      case .openURL(let u): front = "Google Chrome"; page = u
      default: break
      }
    }
  }
}

final class Log: @unchecked Sendable {
  private let lock = NSLock()
  private var all: [String] = []
  private(set) var failure: String?
  func add(_ s: String) { lock.withLock { all.append(s) }; print("    " + s) }
  func fail(_ s: String) { lock.withLock { failure = s } }
}

/// The sound of a sentence, spoken by the Mac, as 16 kHz mono samples.
func speak(_ text: String, voice: String) throws -> [Int16] {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).wav")
  defer { try? FileManager.default.removeItem(at: file) }
  let p = Process()
  p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
  p.arguments = ["-v", voice, "-o", file.path, "--file-format=WAVE", "--data-format=LEI16@16000", text]
  try p.run(); p.waitUntilExit()
  let d = try Data(contentsOf: file)
  guard p.terminationStatus == 0, let chunk = d.range(of: Data("data".utf8)) else { throw TalkError("say made no sound") }
  let body = d.subdata(in: chunk.upperBound + 4 ..< d.count)
  return body.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
}

/// Plays the sound to the app's Hearer at real speed, with a quiet room before and after it.
@MainActor func hear(_ sound: [Int16]) async throws -> String {
  var turn: Result<String, Deaf>?
  let hearer = Hearer(ask: fliskWords(), onPartial: { _ in }, onTurn: { turn = .success($0) }, onDeaf: { turn = .failure($0) })
  func room(_ seconds: Double) -> [Int16] { (0..<Int(seconds * 16_000)).map { _ in Int16.random(in: -20...20) } }
  let all = room(0.5) + sound + room(25)
  let spoken = 8000 + sound.count           // where the sentence ends
  var at = 0, quiet = Date()
  while turn == nil, at + 320 <= all.count {
    hearer.take(Array(all[at..<at + 320])); at += 320
    if at < spoken { quiet = Date() }
    try await Task.sleep(for: .milliseconds(20))
  }
  switch turn {
  case .success(let words): print(String(format: "  understood %.1f s after the last sound", Date().timeIntervalSince(quiet))); return words
  case .failure(let why): throw TalkError("Could not hear it: \(why)")
  case nil: throw TalkError("Could not hear it: no words came back")
  }
}

let args = Array(CommandLine.arguments.dropFirst())
let free = args.contains("--flisk")
let voice = args.firstIndex(of: "--voice").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "Samantha"
let times = args.firstIndex(of: "--times").flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil } ?? 3
let sentence = "Open new tab, docs dot new."
let config = free ? BrainConfig(baseURL: BrainConfig.fliskGuestURL, model: BrainConfig.fliskModel, key: "") : BrainConfig.claudeLogin

var failures = 0
for n in 1...max(1, times) {
  print("run \(n): saying \"\(sentence)\" (\(voice), \(free ? "Flisk free AI" : "signed-in Claude"))")
  do {
    let heard = try await hear(try speak(sentence, voice: voice))
    print("  heard: \(heard)")
    let mac = FakeMac(), log = Log()
    let loop = TalkLoop(reader: mac, runner: mac, brain: MessagesBrain(config: config), dryRun: false,
      confirm: { q in log.add("asked: \(q)"); return true },
      onEvent: { e in
        switch e {
        case .acting(let a): log.add("step: \(a)")
        case .said(let t), .finished(let t): log.add("end: \(t)")
        case .failed(let t): log.add("FAILED: \(t)"); log.fail(t)
        default: break
        }
      })
    await loop.handle(tidySpeech(heard))   // what the app does with every sentence
    let opened = mac.done.contains { if case .openURL(let u) = $0 { return u.hasPrefix("https://docs.new") }; return false }
    if log.failure != nil || !opened { failures += 1; print("  result: FAIL, docs.new \(opened ? "opened, then an error" : "did not open")") }
    else { print("  result: PASS, docs.new opened") }
  } catch {
    failures += 1; print("  result: FAIL, \((error as? TalkError)?.message ?? "\(error)")")
  }
}
print("\(max(1, times) - failures) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
