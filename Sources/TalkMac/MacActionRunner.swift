// Runs one action against the app that was read. Every event goes to that app's pid, never to the whole system,
// so the person's pointer and keyboard stay theirs.
import AppKit
import ApplicationServices
import TalkCore

public final class MacActionRunner: ActionRunner, @unchecked Sendable {
  private let reader: AXScreenReader
  public init(reader: AXScreenReader) { self.reader = reader }

  public func run(_ action: Action, on screen: Screen) async throws {
    switch action {
    case .say, .done: return
    case .open(let name): if let s = address(name) { try openURL(s) } else { try await openApp(name) }
    case .openURL(let s): try openURL(s)
    case .click(let id): try click(id, screen)
    case .type(let text, let id): try type(text, id, screen)
    case .press(let combo): try press(combo, screen)
    case .scroll(let d): try scroll(d, screen)
    }
  }

  // MARK: guards

  private func ensureAllowed() throws {
    guard AXIsProcessTrusted() else {
      throw TalkError("Flisk Control needs Accessibility. Turn it on in System Settings > Privacy & Security > Accessibility.")
    }
  }

  /// The app, its window and its web page are still the ones that were read.
  private func appPID(_ screen: Screen) throws -> pid_t {
    try ensureAllowed()
    let app = try reader.currentApp()
    guard app.processIdentifier == reader.readPID, app.bundleIdentifier ?? "" == screen.bundleID else {
      throw TalkError("The front app changed. Look again.")
    }
    guard reader.stillInFront(app) else { throw TalkError("Another window or page is in front now. Look again.") }
    return app.processIdentifier
  }

  /// The element is still there and still the same kind of thing.
  private func target(_ id: Int, _ screen: Screen) throws -> (el: AXUIElement, pid: pid_t, info: Element) {
    let pid = try appPID(screen)
    guard let info = screen.element(id), let found = reader.entry(id), found.pid == pid else {
      throw TalkError("I cannot find item \(id) any more. Look again.")
    }
    AXUIElementSetMessagingTimeout(found.entry.el, 0.5)
    guard let role = AX.string(found.entry.el, "AXRole"),
          AXScreenReader.shortRole(role, AX.string(found.entry.el, "AXSubrole") ?? "").map({ $0 == found.entry.role }) ?? (found.entry.role == "button")
    else { throw TalkError("Item \(id) is gone. Look again.") }
    return (found.entry.el, pid, info)
  }

  private static let passwordMessage = "That is a password field. I never type into password fields."

  // MARK: click

  private func click(_ id: Int, _ screen: Screen) throws {
    let t = try target(id, screen)
    if AX.actions(t.el).contains("AXPress") {
      // A button that opens a sheet can time out although it was pressed. Pressing again could send or delete twice.
      let r = AXUIElementPerformAction(t.el, "AXPress" as CFString)
      if r == .success || r == .cannotComplete { return }
    }
    if t.info.role == "field", AX.set(t.el, "AXFocused", kCFBooleanTrue) { return }
    guard let f = AX.frame(t.el), f.width > 0, f.height > 0 else { throw TalkError(t.info.local ? "I cannot click that." : "I cannot click \"\(t.info.label)\".") }
    clickAt(CGPoint(x: f.midX, y: f.midY), pid: t.pid)
  }

  private func clickAt(_ p: CGPoint, pid: pid_t) {
    let src = CGEventSource(stateID: .privateState)
    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
      let e = CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
      e?.setIntegerValueField(.mouseEventClickState, value: 1)
      e?.postToPid(pid)
      usleep(20_000)
    }
  }

  // MARK: type

  private func type(_ text: String, _ id: Int?, _ screen: Screen) throws {
    let pid = try appPID(screen)
    let appEl = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(appEl, 0.5)
    var el: AXUIElement
    if let id {
      let t = try target(id, screen)
      if t.info.secure || AX.isSecure(t.el) { throw TalkError(Self.passwordMessage) }
      el = t.el
      if !(AX.copy(el, "AXFocused") as? Bool ?? false) {
        if !AX.set(el, "AXFocused", kCFBooleanTrue), let f = AX.frame(el) { clickAt(CGPoint(x: f.midX, y: f.midY), pid: pid) }
        usleep(60_000)
      }
    } else {
      guard let f = AX.element(appEl, "AXFocusedUIElement") else { throw TalkError("Nothing is ready for typing. Pick a field first.") }
      el = f
    }
    // Check again after focusing: where the text would really land must not be a password field.
    if let focused = AX.element(appEl, "AXFocusedUIElement") {
      if AX.isSecure(focused) { throw TalkError(Self.passwordMessage) }
      if id == nil { el = focused }
    }
    if AX.isSecure(el) { throw TalkError(Self.passwordMessage) }
    if text.isEmpty { return }

    if insertWithAX(text, into: el) { return }
    // Last resort: key events to the app. Re-check, since focus may have moved.
    if let focused = AX.element(appEl, "AXFocusedUIElement"), AX.isSecure(focused) { throw TalkError(Self.passwordMessage) }
    typeEvents(text, pid: pid)
  }

  /// Sets the text through Accessibility and reads it back. False means it did not take, so nothing is assumed.
  private func insertWithAX(_ text: String, into el: AXUIElement) -> Bool {
    let before = AX.string(el, "AXValue") ?? ""
    if AX.settable(el, "AXSelectedText"), AX.set(el, "AXSelectedText", text as CFString) {
      let after = AX.string(el, "AXValue") ?? ""
      if after != before, after.contains(text) { return true }
    }
    if AX.settable(el, "AXValue") {
      let now = AX.string(el, "AXValue") ?? ""
      let want = now + text
      if AX.set(el, "AXValue", want as CFString), AX.string(el, "AXValue") == want { return true }
    }
    return false
  }

  private func typeEvents(_ text: String, pid: pid_t) {
    let src = CGEventSource(stateID: .privateState)
    for line in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
      if line.offset > 0 { key(36, [], pid, src) }
      let units = Array(String(line.element).utf16)
      var i = 0
      while i < units.count {
        let chunk = Array(units[i..<min(i + 16, units.count)]); i += 16
        for down in [true, false] {
          let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down)
          e?.flags = []
          e?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
          e?.postToPid(pid)
        }
        usleep(5_000)
      }
    }
  }

  private func key(_ code: CGKeyCode, _ flags: CGEventFlags, _ pid: pid_t, _ src: CGEventSource?) {
    for down in [true, false] {
      let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)
      e?.flags = flags
      e?.postToPid(pid)
      usleep(8_000)
    }
  }

  // MARK: press, scroll

  private func press(_ text: String, _ screen: Screen) throws {
    let pid = try appPID(screen)
    let combo = try Keys.parse(text)
    // A plain letter would be typed, so the password rule applies to it too.
    if combo.isChar, combo.flags.intersection([.maskCommand, .maskControl]).isEmpty,
       let f = AX.element(AXUIElementCreateApplication(pid), "AXFocusedUIElement"), AX.isSecure(f) {
      throw TalkError(Self.passwordMessage)
    }
    key(combo.code, combo.flags, pid, CGEventSource(stateID: .privateState))
  }

  private func scroll(_ d: Direction, _ screen: Screen) throws {
    let pid = try appPID(screen)
    let (dy, dx): (Int32, Int32) = switch d { case .up: (8, 0); case .down: (-8, 0); case .left: (0, 8); case .right: (0, -8) }
    let e = CGEvent(scrollWheelEvent2Source: CGEventSource(stateID: .privateState), units: .line, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0)
    if let w = reader.windowFrame { e?.location = CGPoint(x: w.midX, y: w.midY) }   // over the content
    e?.postToPid(pid)
  }

  // MARK: open

  private static let appFolders = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                                   "/Applications/Utilities", NSHomeDirectory() + "/Applications"]

  private func openApp(_ name: String) async throws {
    let want = name.lowercased().replacingOccurrences(of: ".app", with: "").trimmingCharacters(in: .whitespaces)
    guard !want.isEmpty else { throw TalkError("Which app should I open?") }
    var found: [URL] = []
    for dir in Self.appFolders {
      for f in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where f.lowercased().hasSuffix(".app") {
        found.append(URL(fileURLWithPath: dir).appendingPathComponent(f))
      }
    }
    func title(_ u: URL) -> String { u.deletingPathExtension().lastPathComponent.lowercased() }
    let starts = found.filter { title($0).hasPrefix(want) }
    // An exact name wins. A start of a name only counts when it is the one app that fits.
    guard let url = found.first(where: { title($0) == want }) ?? (starts.count == 1 ? starts[0] : nil) else {
      throw TalkError(starts.count > 1 ? "More than one app starts with \"\(name)\". Say the full name." : "I could not find an app called \"\(name)\".")
    }
    do { _ = try await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) }
    catch { throw TalkError("I could not open \(name).") }
  }

  private func openURL(_ s: String) throws {
    guard let u = URL(string: s.trimmingCharacters(in: .whitespaces)), let scheme = u.scheme?.lowercased(),
          scheme == "http" || scheme == "https", let host = u.host, !host.isEmpty else {
      throw TalkError("I only open web addresses that start with http or https.")
    }
    guard NSWorkspace.shared.open(u) else { throw TalkError("I could not open that address.") }
  }
}
