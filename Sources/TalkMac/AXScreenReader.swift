// Reads the front app's focused window as a short list of things the person could act on.
import AppKit
import ApplicationServices
import TalkCore

public final class AXScreenReader: ScreenReader, @unchecked Sendable {
  struct Entry { let el: AXUIElement; let role: String }
  private let targetPID: pid_t?
  private let lock = NSLock()
  private var entries: [Int: Entry] = [:]
  private var lastPID: pid_t = 0
  private var lastWindow: CGRect?
  private var lastWindowEl: AXUIElement?
  private var lastPage = ""
  private var lastOther: pid_t?          // the last front app that was not us

  // The app makes a new reader for each request, so what was already asked of an app is kept for the whole process.
  private static let askLock = NSLock()
  nonisolated(unsafe) private static var manualDone = Set<pid_t>()
  nonisolated(unsafe) private static var enhancedDone = Set<pid_t>()

  public init(targetPID: pid_t? = nil) { self.targetPID = targetPID }

  public func read() async throws -> Screen {
    try await withCheckedThrowingContinuation { cont in
      DispatchQueue.global(qos: .userInitiated).async {
        do { cont.resume(returning: try self.readNow()) } catch { cont.resume(throwing: error) }
      }
    }
  }

  // MARK: used by the runner

  func entry(_ id: Int) -> (entry: Entry, pid: pid_t)? {
    lock.lock(); defer { lock.unlock() }
    return entries[id].map { ($0, lastPID) }
  }
  /// Where an item of the latest read is on screen, or the focused item for nil.
  public func frame(of id: Int?, in screen: Screen) -> CGRect? {
    guard let i = id ?? screen.elements.first(where: { $0.focused })?.id, let e = entry(i) else { return windowFrame }
    return AX.frame(e.entry.el)
  }
  var readPID: pid_t { lock.lock(); defer { lock.unlock() }; return lastPID }
  var windowFrame: CGRect? { lock.lock(); defer { lock.unlock() }; return lastWindow }

  /// The window and the web page that were read are still the ones in front. Checked right before every click and key.
  func stillInFront(_ app: NSRunningApplication) -> Bool {
    lock.lock(); let was = lastWindowEl, page = lastPage; lock.unlock()
    let appEl = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(appEl, 0.25)
    guard let was, let now = Self.frontWindow(appEl), CFEqual(was, now) else { return false }
    return !isBrowser(app.bundleIdentifier ?? "") || Self.page(in: now) == page
  }

  private static func frontWindow(_ appEl: AXUIElement) -> AXUIElement? {
    AX.element(appEl, "AXFocusedWindow") ?? AX.element(appEl, "AXMainWindow") ?? (AX.copy(appEl, "AXWindows") as? [AXUIElement])?.first
  }

  /// The address of the page a browser window shows, or "" when there is none. Looks around the page, never into it.
  private static func page(in win: AXUIElement) -> String {
    let clip = AX.frame(win), end = Date().addingTimeInterval(0.6)
    var stack = [win], seen = 0
    while let el = stack.popLast(), seen < 600, Date() < end {
      seen += 1
      AXUIElementSetMessagingTimeout(el, 0.25)
      let v = AX.batch(el, ["AXRole", "AXPosition", "AXSize", "AXChildren", "AXVisibleChildren"])
      if let clip, let p = AX.point(v[1]), let s = AX.size(v[2]), s.width > 0, s.height > 0, !CGRect(origin: p, size: s).intersects(clip) { continue }
      if (v[0] as? String) == "AXWebArea" {
        if let a = webAddress(el) { return a }
        continue
      }
      let kids = ((v[4] as? [AXUIElement]).flatMap { $0.isEmpty ? nil : $0 }) ?? (v[3] as? [AXUIElement]) ?? []
      stack.append(contentsOf: kids.reversed())
    }
    return ""
  }

  private static func webAddress(_ el: AXUIElement) -> String? {
    guard let v = AX.copy(el, "AXURL") else { return nil }
    return ((v as? URL)?.absoluteString ?? (v as? String)).flatMap(pageAddress)
  }

  /// The app we act on: the target, else the front app, never ourselves.
  func currentApp() throws -> NSRunningApplication {
    if let t = targetPID {
      if let a = NSRunningApplication(processIdentifier: t), !a.isTerminated { return a }
      throw TalkError("That app has closed.")
    }
    let me = ProcessInfo.processInfo.processIdentifier
    lock.lock(); defer { lock.unlock() }
    if let f = NSWorkspace.shared.frontmostApplication, f.processIdentifier != me {
      lastOther = f.processIdentifier
      return f
    }
    if let p = lastOther, let a = NSRunningApplication(processIdentifier: p), !a.isTerminated { return a }
    throw TalkError("I cannot tell which app you are using. Click it first.")
  }

  // MARK: reading

  private static let attrs = ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXPlaceholderValue", "AXHelp",
                              "AXEnabled", "AXFocused", "AXPosition", "AXSize", "AXChildren", "AXVisibleChildren",
                              "AXTitleUIElement", "AXSelected"]
  private static let maxNodes = 1500, maxActionable = 120, maxTexts = 12, budget = 1.2

  private struct Draft { var el: AXUIElement; var role: String; var label: String; var value: String; var secure: Bool; var focused: Bool; var text: Bool; var around = false; var otherPage = false }

  private func readNow() throws -> Screen {
    guard AXIsProcessTrusted() else {
      throw TalkError("Flisk Control needs Accessibility. Turn it on in System Settings > Privacy & Security > Accessibility.")
    }
    let app = try currentApp()
    let pid = app.processIdentifier
    let appEl = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(appEl, 0.25)
    wakeUp(appEl, pid)

    guard let win = Self.frontWindow(appEl) else {
      throw TalkError("\(app.localizedName ?? "The app") has no open window.")
    }
    AXUIElementSetMessagingTimeout(win, 0.25)
    let winFrame = AX.frame(win)
    var deadline = Date().addingTimeInterval(Self.budget)

    let windowTitle = Self.clean(AX.string(win, "AXTitle") ?? "")
    let quiet = isCarefulApp(app.bundleIdentifier ?? "")          // terminals, settings, password managers: no values, no captions
    let browser = isBrowser(app.bundleIdentifier ?? "")           // around the page are other tabs and bookmarks: kept on this Mac
    var drafts: [Draft] = []
    var visited = 0
    var counts = (actionable: 0, texts: 0)
    var cut = false                                               // the window has more in it than was read
    var pageBuilt = false                                         // a web page with something in it was seen
    var front: AXUIElement?                                       // the first page: a second one beside it (split view, side panel) is not told

    func walk(_ root: AXUIElement, clip: CGRect?) {
      var stack: [(AXUIElement, Int?, Bool, Bool)] = [(root, nil, browser, false)]
      while let (el, owner, outside, wasOther) = stack.popLast() {
        if visited >= Self.maxNodes || Date() > deadline { cut = true; return }
        visited += 1
        AXUIElementSetMessagingTimeout(el, 0.25)
        let v = AX.batch(el, Self.attrs)
        let role = (v[0] as? String) ?? "", sub = (v[1] as? String) ?? ""
        let frame: CGRect? = AX.point(v[8]).flatMap { p in AX.size(v[9]).map { CGRect(origin: p, size: $0) } }
        if let f = frame, let clip, f.width > 0, f.height > 0, !f.intersects(clip) { continue }  // off screen: skip the subtree

        let short = Self.shortRole(role, sub)
        let secure = sub == "AXSecureTextField"
        var label = Self.clean([v[2], v[3], v[4], v[5]].compactMap { $0 as? String }.first { !Self.clean($0).isEmpty } ?? "")
        var around = outside, other = wasOther
        if outside, !wasOther, role == "AXWebArea", Self.webAddress(el) != nil {
          if front == nil { front = el; around = false } else { other = true }
        }
        let isText = short == "text"
        var childOwner = owner

        if isText {
          // Static text: its own words, either as context or as the label of the control it sits in.
          let words = Self.clean(AX.string(el, "AXValue") ?? label)
          if !words.isEmpty, words != windowTitle {
            if let o = owner {                                     // inside a control: its words are the label
              if o >= 0, drafts[o].label.isEmpty { drafts[o].label = words }
            } else if !quiet && !around && counts.texts < Self.maxTexts {
              counts.texts += 1
              drafts.append(Draft(el: el, role: "text", label: words, value: "", secure: false, focused: false, text: true))
            }
          }
        } else if let kind = short ?? Self.pressableGroup(role, label, el) {
          let enabled = (v[6] as? Bool) ?? true
          if enabled, kind != "row", counts.actionable >= Self.maxActionable { cut = true }
          if kind == "row" || (enabled && counts.actionable < Self.maxActionable) {
            if label.isEmpty, let tv = v[12], CFGetTypeID(tv) == AXUIElementGetTypeID() {
              let t = tv as! AXUIElement
              label = Self.clean(AX.string(t, "AXTitle") ?? AX.string(t, "AXValue") ?? "")
            }
            if kind == "tab" { label = tabName(label) }
            var value = ""
            if secure || (kind == "field" && Self.looksSecret(label)) { value = "(hidden)" }   // the value is never read
            else if !quiet && (kind == "field" || kind == "checkbox" || kind == "menu") { value = Self.readValue(el, kind) }
            if enabled {
              counts.actionable += 1
              drafts.append(Draft(el: el, role: kind, label: label, value: value, secure: secure,
                                  focused: (v[7] as? Bool) ?? false, text: false, around: around, otherPage: other))
              childOwner = kind == "field" ? nil : (label.isEmpty ? drafts.count - 1 : -1)
            }
          }
        }
        // A secret field's own children can hold the text that was typed into it.
        if secure || (short == "field" && Self.looksSecret(label)) { continue }
        let kids = ((v[11] as? [AXUIElement]).flatMap { $0.isEmpty ? nil : $0 }) ?? (v[10] as? [AXUIElement]) ?? []
        if role == "AXWebArea", !kids.isEmpty { pageBuilt = true }
        for k in kids.reversed() { stack.append((k, childOwner, around, other)) }
      }
    }

    func pass() {
      // An open menu sits on top of the window, so it comes first.
      if let bar = AX.element(appEl, "AXMenuBar"), let items = AX.copy(bar, "AXChildren") as? [AXUIElement] {
        for item in items where (AX.copy(item, "AXSelected") as? Bool) == true {
          for menu in (AX.copy(item, "AXChildren") as? [AXUIElement]) ?? [] { walk(menu, clip: nil) }
        }
      }
      walk(win, clip: winFrame)
    }
    pass()
    var ready = true
    if askEnhanced(app, appEl) {
      // Chromium and Electron fill their tree in over a second or two after the first request. Look until it stops growing.
      // A browser that has only just started can need longer, and without its page there is nothing to act on (docs/adr/0012).
      let start = Date()
      var before = -1, end = browser ? 8.0 : 2.5
      while Date().timeIntervalSince(start) < end {
        Thread.sleep(forTimeInterval: 0.2)
        drafts.removeAll(); visited = 0; front = nil; counts = (0, 0); cut = false; pageBuilt = false; deadline = Date().addingTimeInterval(Self.budget); pass()
        if counts.actionable >= 3, drafts.count == before, pageBuilt || !browser, Date().timeIntervalSince(start) > 0.8 { break }
        if pageBuilt, end == 8 { end = max(2.5, Date().timeIntervalSince(start) + 1.5) }   // the page is there: only let it settle
        before = drafts.count
      }
      ready = pageBuilt || !browser
    }
    if cut { addTabs(of: win, clip: winFrame, around: browser, to: &drafts) }

    // The focused field is always checked, even when the list was cut short: a password field must never go unseen.
    if let f = AX.element(appEl, "AXFocusedUIElement"), AX.isSecure(f), !drafts.contains(where: { CFEqual($0.el, f) }) {
      AXUIElementSetMessagingTimeout(f, 0.25)
      drafts.append(Draft(el: f, role: "field", label: Self.clean(AX.string(f, "AXTitle") ?? AX.string(f, "AXDescription") ?? "Password"),
                          value: "(hidden)", secure: true, focused: true, text: false))
    }

    // Big apps overflow the list before it reaches the box being typed in, and then every word typed there is asked about.
    if let f = AX.element(appEl, "AXFocusedUIElement"), !AX.isSecure(f), !drafts.contains(where: { CFEqual($0.el, f) }),
       Self.shortRole(AX.string(f, "AXRole") ?? "", AX.string(f, "AXSubrole") ?? "") == "field" {
      AXUIElementSetMessagingTimeout(f, 0.25)
      let label = Self.clean(AX.string(f, "AXTitle") ?? AX.string(f, "AXDescription") ?? "")
      let value = Self.looksSecret(label) ? "(hidden)" : quiet ? "" : Self.readValue(f, "field")
      drafts.append(Draft(el: f, role: "field", label: label, value: value, secure: false, focused: true, text: false, around: browser && !Self.inPage(f)))
    }

    let ownTabs = !browser && areWindowTabs(drafts.filter { $0.role == "tab" }.map(\.label), window: windowTitle)
    let strict = browser && !isTestedBrowser(app.bundleIdentifier ?? "")
    var elements: [Element] = [], map: [Int: Entry] = [:]
    let named = Set(drafts.filter { !$0.text }.map(\.label))       // a caption that only repeats a control's name adds nothing
    for d in drafts where !(d.text && named.contains(d.label)) && !(d.label.isEmpty && d.role != "field" && d.role != "checkbox") {
      let id = elements.count + 1
      elements.append(Element(id: id, role: d.role, label: d.label, value: d.value, secure: d.secure, focused: d.focused,
                              local: d.otherPage || (d.around && (strict || staysLocal(role: d.role, label: d.label))) || (ownTabs && d.role == "tab")))
      map[id] = Entry(el: d.el, role: d.role)
    }
    let page = browser ? Self.page(in: win) : ""                  // last: Chromium shows its page only after the first look
    lock.lock(); entries = map; lastPID = pid; lastWindow = winFrame; lastWindowEl = win; lastPage = page; lock.unlock()
    return Screen(app: app.localizedName ?? "App", bundleID: app.bundleIdentifier ?? "",
                  window: windowTitle, elements: elements, page: page, ready: ready)
  }

  /// A very long page can use up the whole look before the tabs are reached. They get a look of their own, never into the page.
  private func addTabs(of win: AXUIElement, clip: CGRect?, around: Bool, to drafts: inout [Draft]) {
    let end = Date().addingTimeInterval(0.6)
    var stack = [win], seen = 0, added = 0
    while let el = stack.popLast(), seen < 800, added < 200, Date() < end {
      seen += 1
      AXUIElementSetMessagingTimeout(el, 0.25)
      let v = AX.batch(el, ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXPosition", "AXSize", "AXChildren", "AXVisibleChildren"])
      let role = (v[0] as? String) ?? ""
      if role == "AXWebArea" { continue }
      if let clip, let p = AX.point(v[4]), let s = AX.size(v[5]), s.width > 0, s.height > 0, !CGRect(origin: p, size: s).intersects(clip) { continue }
      if Self.shortRole(role, (v[1] as? String) ?? "") == "tab" {
        let label = [v[2], v[3]].compactMap { ($0 as? String).map(Self.clean) }.first { !$0.isEmpty } ?? ""
        if !label.isEmpty, !drafts.contains(where: { CFEqual($0.el, el) }) {
          added += 1
          drafts.append(Draft(el: el, role: "tab", label: tabName(label), value: "", secure: false, focused: false, text: false, around: around))
        }
        continue
      }
      let kids = ((v[7] as? [AXUIElement]).flatMap { $0.isEmpty ? nil : $0 }) ?? (v[6] as? [AXUIElement]) ?? []
      stack.append(contentsOf: kids.reversed())
    }
  }

  /// Is this inside a web page, or is it the browser's own, such as the address field?
  private static func inPage(_ el: AXUIElement) -> Bool {
    var at: AXUIElement? = el
    for _ in 0..<60 {
      guard let e = at else { return false }
      AXUIElementSetMessagingTimeout(e, 0.25)
      if AX.string(e, "AXRole") == "AXWebArea", webAddress(e) != nil { return true }
      at = AX.element(e, "AXParent")
    }
    return false
  }

  /// Chromium and Electron build their tree only when asked.
  private func wakeUp(_ appEl: AXUIElement, _ pid: pid_t) {
    Self.askLock.lock(); let first = Self.manualDone.insert(pid).inserted; Self.askLock.unlock()
    if first { AX.set(appEl, "AXManualAccessibility", kCFBooleanTrue) }
  }
  /// True only the first time for this process, and only for Chromium and Electron: turning this on in a
  /// native app can switch off its window animations.
  private func askEnhanced(_ app: NSRunningApplication, _ appEl: AXUIElement) -> Bool {
    let pid = app.processIdentifier
    guard Self.isChromium(app) else { return false }
    Self.askLock.lock(); let first = Self.enhancedDone.insert(pid).inserted; Self.askLock.unlock()
    if first { AX.set(appEl, "AXEnhancedUserInterface", kCFBooleanTrue) }
    return first
  }

  private static func pressableGroup(_ role: String, _ label: String, _ el: AXUIElement) -> String? {
    guard ["AXGroup", "AXImage", "AXUnknown"].contains(role), !label.isEmpty, AX.actions(el).contains("AXPress") else { return nil }
    return "button"
  }

  static func shortRole(_ role: String, _ sub: String) -> String? {
    switch role {
    case "AXButton", "AXDisclosureTriangle": return sub == "AXTabButton" ? "tab" : "button"
    case "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField": return "field"
    case "AXLink": return "link"
    case "AXMenuItem", "AXMenuBarItem", "AXMenuButton", "AXPopUpButton": return "menu"
    case "AXCheckBox", "AXSwitch": return "checkbox"
    case "AXRadioButton": return sub == "AXTabButton" ? "tab" : "checkbox"
    case "AXTab": return "tab"
    case "AXRow": return "row"
    case "AXStaticText", "AXHeading": return "text"
    default: return nil
    }
  }

  private static func readValue(_ el: AXUIElement, _ kind: String) -> String {
    guard let v = AX.copy(el, "AXValue") else { return "" }
    if let s = v as? String { return clean(s) }
    if let n = v as? NSNumber { return kind == "checkbox" ? (n.intValue == 0 ? "off" : "on") : clean(n.stringValue) }
    return ""
  }

  /// One line, collapsed spaces, at most 60 characters. A cut label ends in an ellipsis, so the gate knows the end is hidden.
  static func clean(_ s: String) -> String {
    let one = s.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    return one.count > 60 ? String(one.prefix(59)) + "\u{2026}" : one
  }

  /// Names that say the value is a secret even when the system does not mark the field as a password field.
  static func looksSecret(_ label: String) -> Bool {
    label.range(of: #"passw|passcode|passphrase|secret|token|(api|private).?key|(recovery|seed).?(phrase|key)|credit.?card|card.?(number|num|no)|\bcvc|\bcvv|(security|verification|confirmation|sms|auth) ?code|^code$|one.?time|\botp\b|\b2fa\b|\bpin\b|\biban\b|\bssn\b|пароль|код підтверджен|код подтвержден|номер карт|contraseña|mot de passe|passwort|wachtwoord|senha"#,
                options: [.regularExpression, .caseInsensitive]) != nil
  }

  /// Chromium and Electron apps keep their Accessibility tree empty until asked.
  static func isChromium(_ app: NSRunningApplication) -> Bool {
    guard let dir = app.bundleURL?.appendingPathComponent("Contents/Frameworks").path,
          let names = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return false }
    return names.contains { n in
      let l = n.lowercased()
      return ["electron", "chrom", "brave", "edge framework", "opera", "vivaldi"].contains { l.contains($0) }
    }
  }
}
