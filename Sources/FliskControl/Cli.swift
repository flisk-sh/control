// Headless mode for testing: flisk-control --say "open Notes" [--dry-run] [--target-pid N] [--base-url URL] [--model M] [--key-file PATH] [--site HOST]
// One line per event. A confirmation is asked on stdin as y/n; end of input means no.
// --site HOST acts only while that site is in front, and reads no other page to the AI.
// Exit code: 0 finished, 1 failed, 2 stopped or declined. There is no flag that skips confirmations.
#if TESTING
import Foundation
import TalkCore
import TalkMac

private final class Outcome: @unchecked Sendable {
  private let lock = NSLock()
  private var last = "none"
  private var declined = false
  func set(_ s: String) { lock.withLock { last = s } }
  func decline() { lock.withLock { declined = true } }
  var sawEnd: Bool { lock.withLock { last != "none" } }
  var code: Int32 {
    lock.withLock {
      if declined || last == "stopped" { return 2 }
      return last == "finished" || last == "said" ? 0 : 1
    }
  }
}

private let outLock = NSLock()
private func line(_ s: String) {
  outLock.withLock { print(s.replacingOccurrences(of: "\n", with: " ")); fflush(stdout) }
}

func runCLI(_ args: [String]) -> Never {
  func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
  guard let say = value("--say"), !say.isEmpty else { line("failed: --say needs some words."); exit(1) }
  let dry = args.contains("--dry-run")
  let site = value("--site")
  // A limit that was asked for but is empty must not turn into no limit.
  if args.contains("--site"), site == nil || site!.isEmpty || site!.hasPrefix("--") { line("failed: --site needs a host, such as example.com."); exit(1) }
  let outcome = Outcome()

  // The saved Flisk key is used only for the Flisk address. Any other address gets only the key the caller gives.
  var base = BrainConfig.fliskBaseURL
  if let b = value("--base-url") {
    guard let u = URL(string: b), u.scheme != nil else { line("failed: --base-url is not an address."); exit(1) }
    base = u
  }
  var key = base == BrainConfig.fliskBaseURL ? KeyStore.read(.flisk) : ""
  if let path = value("--key-file") {
    guard let s = try? String(contentsOfFile: path, encoding: .utf8) else { line("failed: The key file could not be read."); exit(1) }
    key = s.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  if base == BrainConfig.fliskBaseURL && key.isEmpty { base = BrainConfig.fliskGuestURL }
  let config = BrainConfig(baseURL: base, model: value("--model") ?? BrainConfig.fliskModel, key: key, chat: args.contains("--chat"))
  let pid = value("--target-pid").flatMap { Int32($0) }

  let ax = AXScreenReader(targetPID: pid)
  let reader = RecordingReader(ax)
  let loop = TalkLoop(
    reader: reader, runner: MacActionRunner(reader: ax), brain: MessagesBrain(config: config), dryRun: dry, site: site,
    confirm: { question in
      line("confirm: \(question) (y/n)")
      let yes: Bool = await withCheckedContinuation { c in
        DispatchQueue.global().async { c.resume(returning: ["y", "yes"].contains((readLine() ?? "").lowercased())) }
      }
      if !yes { outcome.decline() }
      return yes
    },
    onEvent: { event in
      switch event {
      case .asking: break                       // the question itself is printed by confirm
      case .thinking: line("thinking")
      case .acting(let a): if let t = describe(a, screen: reader.last, dryRun: dry) { line("acting: \(t)") }
      case .said(let t): outcome.set("said"); line("said: \(t)")
      case .finished(let t): outcome.set("finished"); line("finished: \(t)")
      case .failed(let t): outcome.set("failed"); line("failed: \(t)")
      case .stopped: outcome.set("stopped"); line("stopped")
      }
    })

  let task = Task { await loop.handle(say) }
  signal(SIGINT, SIG_IGN)
  let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
  sigint.setEventHandler { task.cancel() }
  sigint.resume()
  Task {
    await task.value
    if outcome.code == 1 && !outcome.sawEnd { line("failed: Nothing happened.") }
    exit(outcome.code)
  }
  dispatchMain()
}
#endif
