// Small pieces shared by the menu-bar app and the headless --say mode.
import Foundation
import TalkCore

/// Remembers the last screen read, so the HUD can say "Clicking Save in Notes" instead of "Clicking 7".
final class RecordingReader: ScreenReader, @unchecked Sendable {
  private let inner: ScreenReader
  private let lock = NSLock()
  private var screen: Screen?
  init(_ inner: ScreenReader) { self.inner = inner }
  var last: Screen? { lock.withLock { screen } }
  func read() async throws -> Screen {
    let s = try await inner.read()
    lock.withLock { screen = s }
    return s
  }
}

/// Builds the real brain only when the model is needed, so simple commands work with no key at all.
struct ChosenBrain: Brain {
  let config: Result<BrainConfig, TalkError>
  var before: [Talk] = []
  func next(request: String, screen: Screen, history: [Step]) async throws -> [Action] {
    switch config {
    case .success(let c): return try await MessagesBrain(config: c, before: before).next(request: request, screen: screen, history: history)
    case .failure(let e): throw e
    }
  }
}

/// A plain sentence for what is about to happen, or nil when there is nothing to show.
func describe(_ action: Action, screen: Screen?, dryRun: Bool) -> String? {
  func label(_ id: Int) -> String? { screen?.element(id).map(\.label).flatMap { $0.isEmpty ? nil : $0 } }
  func inApp() -> String { screen.map { " in \($0.app)" } ?? "" }
  func short(_ s: String) -> String { s.count > 30 ? String(s.prefix(30)) + "..." : s }
  let (ing, verb, rest): (String, String, String)
  switch action {
  case .click(let id): (ing, verb, rest) = ("Clicking", "click", (label(id) ?? "item \(id)") + inApp())
  case .type(let text, let into):
    (ing, verb, rest) = ("Typing", "type", "\"\(short(text))\"" + (into.flatMap(label).map { " into \($0)" } ?? "") + inApp())
  case .press(let key): (ing, verb, rest) = ("Pressing", "press", key)
  case .scroll(let d): (ing, verb, rest) = ("Scrolling", "scroll", d.rawValue + inApp())
  case .open(let app): (ing, verb, rest) = ("Opening", "open", app)
  case .openURL(let url): (ing, verb, rest) = ("Opening", "open", url)
  case .say, .done: return nil
  }
  return dryRun ? "Would \(verb) \(rest) (dry run)" : "\(ing) \(rest)"
}

/// What to try next, for an error the person can act on.
func nextStep(for message: String) -> String {
  let m = message.lowercased()
  if m.contains("accessibility") { return "Allow Accessibility in System Settings, then try again." }
  if m.contains("password") { return "Type that one yourself." }
  if m.contains("system settings") { return "Then press the talk keys again." }
  if m.contains("settings") { return "Open Settings from the menu bar icon." }
  return "Try again, or say it another way."
}
