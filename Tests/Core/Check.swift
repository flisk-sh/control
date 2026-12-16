import Foundation

nonisolated(unsafe) var passed = 0
nonisolated(unsafe) var failed = 0
nonisolated(unsafe) private var problems: [String] = []

func test(_ name: String, _ body: () async throws -> Void) async {
  problems = []
  do { try await body() } catch { problems.append("threw \(error)") }
  if problems.isEmpty { passed += 1 } else { failed += 1; print("FAIL \(name)\n    " + problems.joined(separator: "\n    ")) }
}
func expect(_ ok: Bool, _ why: String = "", line: Int = #line) { if !ok { problems.append("line \(line) \(why)") } }
func equal<T: Equatable>(_ got: T, _ want: T, line: Int = #line) { if got != want { problems.append("line \(line): got \(got), want \(want)") } }
