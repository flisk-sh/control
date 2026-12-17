import Foundation
import TalkCore

/// A stand-in `claude`: notes each start with its arguments and environment, then does what `body` says with the question in $q.
private func fake(_ body: String) -> (bin: String, log: () -> [String]) {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("control-test-\(UUID().uuidString)")
  try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  let bin = dir.appendingPathComponent("claude").path, log = dir.appendingPathComponent("log").path
  try! "#!/bin/sh\necho \"$* key=[$ANTHROPIC_API_KEY]\" >> '\(log)'\nread -r q\n\(body)\n".write(toFile: bin, atomically: true, encoding: .utf8)
  chmod(bin, 0o755)
  return (bin, { (try? String(contentsOfFile: log, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? [] })
}
private func result(_ text: String, error: Bool = false) -> String {
  "echo '{\"type\":\"system\"}'; echo '{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":\(error),\"result\":\"\(text)\"}'; sleep 5"
}

func claudeLoginTests() async {
  func said(_ c: ClaudeLogin, _ q: String = "hi") async -> String {
    do { return try await c.ask(q, system: "S") } catch { return "error: " + (error is CancellationError ? "cancelled" : error.localizedDescription) }
  }
  await test("the signed-in Claude answers, with no tools, no settings and no key") {
    setenv("ANTHROPIC_API_KEY", "must-not-leak", 1); defer { unsetenv("ANTHROPIC_API_KEY") }
    let f = fake(result("ok")), c = ClaudeLogin(bin: { f.bin })
    equal(await said(c), "ok"); c.cool()
    let line = f.log().first ?? ""
    expect(line.contains("--tools  --system-prompt S") && line.contains("--setting-sources  --strict-mcp-config") && line.contains("--restricted"), line)
    expect(line.hasSuffix("key=[]"), line)
  }
  await test("one started early is the one that answers, once") {
    let f = fake(result("ok")), c = ClaudeLogin(bin: { f.bin })
    c.warm(system: "S"); c.warm(system: "S"); try? await Task.sleep(nanoseconds: 400_000_000)
    expect(f.log().count == 1, "started \(f.log().count)")
    equal(await said(c), "ok"); try? await Task.sleep(nanoseconds: 400_000_000)
    expect(f.log().count == 2, "a spare for the next step: \(f.log().count)"); c.cool()
  }
  await test("an unused one goes away") {
    let f = fake("echo $$ ended >> /dev/null"), c = ClaudeLogin(bin: { f.bin }, keep: 0.2)
    c.warm(system: "S"); try? await Task.sleep(nanoseconds: 700_000_000)
    equal(await said(c), "error: Claude stopped before it answered. Open Terminal, run claude update, then try again."); c.cool()
  }
  await test("why Claude cannot answer is said in plain words") {
    let out = fake(result("Please run /login", error: true)), full = fake(result("You have hit your weekly limit", error: true)), slow = fake("sleep 20")
    for (f, want) in [(out, "not signed in"), (full, "limit is used up"), (slow, "took too long")] {
      let c = ClaudeLogin(bin: { f.bin }, limit: 1.5); let s = await said(c); c.cool()
      expect(s.contains(want), "\(want): \(s)")
    }
    let none = await said(ClaudeLogin(bin: { nil })); expect(none.contains("not on this Mac"), none)
  }
  await test("stopping ends the wait at once") {
    let f = fake("sleep 20"), c = ClaudeLogin(bin: { f.bin }), t = Date()
    let job = Task { await said(c) }
    try? await Task.sleep(nanoseconds: 300_000_000); job.cancel()
    equal(await job.value, "error: cancelled"); c.cool()
    expect(Date().timeIntervalSince(t) < 2, "waited")
  }
}
