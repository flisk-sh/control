// The menu-bar app: press the keys once, talk, and the loop runs when you pause.
import SwiftUI
import AVFoundation
import AppKit
import TalkCore
import TalkMac

@MainActor final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private let prefs = Prefs.shared
  private let hud = Hud()
  private let speaker = Speaker()
  private var hotKey: HotKey?
  private var working = false
  private var listener: Listener?
  private var answering: Listener?   // hears yes or no while a question is open
  private var bySpeech = false       // this request was spoken, so its questions can be answered by voice
  private var talk: [Talk] = [], talkedAt = Date.distantPast   // this conversation, forgotten after five quiet minutes
  private var running: Task<Void, Never>?
  private var item: NSStatusItem!
  private let statusLine = NSMenuItem(title: "Ready", action: nil, keyEquivalent: "")
  private let dryItem = NSMenuItem(title: "Dry run", action: #selector(toggleDry), keyEquivalent: "")
  private let remoteItem = NSMenuItem(title: "", action: #selector(toggleRemote), keyEquivalent: "")
  private lazy var remote = Remote(confirm: { [weak self] q in await self?.hud.confirm(q) ?? false }, dropQuestion: { [weak self] in self?.hud.answer(false) },
                                   doing: { [weak self] t in self?.hud.show(.answer(t)) }, isDry: { [weak self] in self?.prefs.dryRun ?? true })
  private var windows: [String: NSWindow] = [:]
  private var retry: Timer?
  private var generation = 0          // each request gets one; events from an older one are dropped
  private var lastSaid = ""
  private var heard = ""              // what was said so far in this request

  func applicationDidFinishLaunching(_ n: Notification) {
    Task { await Prefs.handOver() }
    LocalVoice.prepare()
    NSApp.setActivationPolicy(.accessory)
    buildMenu()
    if !prefs.firstRunDone { openWelcome() }
    startHotKey()
    #if TESTING
    // For scripts/e2e.sh: --target-pid N --request "words" runs one request against the test app, with every question asked.
    // Never when macOS launched the app (parent 1): another program could pass these to borrow our Accessibility permission.
    if let words = argument("--request"), testPID != nil, getppid() != 1 { start(words) }
    #endif
  }

  /// There is no Dock icon and no main window, so opening the app while it runs would show nothing. Show the settings instead,
  /// or the welcome window while the setup is not finished.
  func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows visible: Bool) -> Bool {
    if !visible { if prefs.firstRunDone { openSettings() } else { openWelcome() } }
    return false
  }

  private func argument(_ flag: String) -> String? {
    let a = CommandLine.arguments
    return a.firstIndex(of: flag).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil }
  }
  private var testPID: pid_t? {
    #if TESTING
    return getppid() == 1 ? nil : argument("--target-pid").flatMap { pid_t($0) }
    #else
    return nil
    #endif
  }

  // MARK: Press to talk

  /// Needs Accessibility. Until it is allowed, try again every two seconds so the key starts working without a restart.
  private func startHotKey() {
    hotKey?.stop(); hotKey = nil
    let key = HotKey(onPress: { [weak self] in self?.pressed() }, onStop: { [weak self] in self?.stopAll() })
    let started = key.start()
    if started { hotKey = key; status("Ready") } else { status("Another app uses the talk keys") }
    // The Esc twice monitor only sees other apps once Accessibility is allowed, so set the keys up again then.
    retry?.invalidate(); retry = nil
    let trusted = AXIsProcessTrusted()
    if started && trusted { return }
    retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
      Task { @MainActor in if AXIsProcessTrusted() == !trusted || !started { self?.startHotKey() } }
    }
  }

  /// One press listens, and a pause ends the request. Pressing again ends it at once, or opens the box for typing when nothing was said.
  private func pressed() {
    if let l = listener {
      if l.hasSpeech { l.finish(); hud.show(.thinking) } else { stopRunning(); typeRequest() }
      return
    }
    if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {   // skipped in the welcome window: ask now
      Task { _ = await Permissions.microphone() }
      return
    }
    stopRunning()                                   // a new request stops the one in progress
    Task.detached { _ = try? await AXScreenReader().read() }    // Electron apps need a second or two to list their controls
    if prefs.brain == .claudeLogin { MessagesBrain.warmClaude(model: prefs.model(.claudeLogin)) }
    let l = Listener()
    do {
      try l.start(onPartial: { [weak self] words in self?.heard = words; self?.hud.show(.listening(words)) },
                  onTurn: { [weak self] words in self?.listener = nil; self?.start(words, spoken: true) },
                  onDeaf: { [weak self] why in self?.listener = nil; self?.deaf(why) })
      listener = l; heard = ""
      hud.show(.listening(""))
      status("Listening")
    } catch {
      fail(error.localizedDescription)
    }
  }

  private func deaf(_ why: Deaf) {
    status("Ready")
    switch why {
    case .quiet: hud.show(.error("I did not hear anything.", "Press the keys once, then talk."))
    case .limit: hud.show(.error("Today's free listening is used up.", "It starts again at midnight UTC. To type, choose Type a request in the menu."))
    case .failed(let reason): hud.show(.error("I had to stop listening.", reason))
    }
  }

  /// The box for typing instead of talking.
  @objc private func typeRequest() {
    stopRunning()
    hud.askText { [weak self] words in self?.start(words) }
  }

  private func start(_ said: String, spoken: Bool = false) {
    let words = tidySpeech(said)
    if Spoken.isStop(words) { hud.show(.answer("Stopped.")); status("Ready"); return }
    bySpeech = spoken
    if Date().timeIntervalSince(talkedAt) > 300 { talk = [] }
    let before = talk; talkedAt = Date()
    talk = talk.suffix(4) + [Talk(said: words, outcome: "not finished")]
    hud.show(.thinking)
    status("Working")
    let mine = generation
    working = true
    running = Task { [weak self] in
      await self?.run(words, before: before, generation: mine)
      if self?.generation == mine { self?.working = false; self?.status("Ready") }
    }
  }

  /// The question on screen, which can also be answered by voice. Other words are a new request, and the question is then a no.
  private func ask(_ q: String, _ mine: Int) async -> Bool {
    guard generation == mine else { return false }
    if bySpeech { hearAnswer(mine) }
    let yes = await hud.confirm(q)
    answering?.cancel(); answering = nil
    return yes
  }
  private func hearAnswer(_ mine: Int) {
    let l = Listener()
    try? l.start(onPartial: { _ in }, onTurn: { [weak self] words in
      guard let self, self.generation == mine else { return }
      self.answering = nil
      switch Spoken(words) {
      case .yes: self.hud.answer(true)
      case .no: self.hud.answer(false)
      case .other where Spoken.isVague(words): self.hearAnswer(mine)
      case .other: self.stopRunning(); self.start(words, spoken: true)
      }
    }, onDeaf: { [weak self] _ in self?.answering = nil })
    answering = l
  }

  private func run(_ heard: String, before: [Talk], generation mine: Int) async {
    lastSaid = ""
    let dry = prefs.dryRun
    let ax = AXScreenReader(targetPID: testPID)
    let reader = RecordingReader(ax)
    let hud = self.hud
    let loop = TalkLoop(
      reader: reader, runner: MacActionRunner(reader: ax), brain: ChosenBrain(config: prefs.config(), before: before), dryRun: dry,
      confirm: { [weak self] q in await self?.ask(q, mine) ?? false },
      onEvent: { [weak self] e in
        // Events come from the loop's task; hop to the main thread in order.
        // The place is looked up now, while the ids still belong to the latest read.
        var spot: CGRect?
        switch e {
        case .asking(let a), .acting(let a): spot = reader.last.flatMap { s in place(of: a).flatMap { ax.frame(of: $0.id, in: s) } }
        default: break
        }
        DispatchQueue.main.async { MainActor.assumeIsolated {
          if self?.generation == mine { self?.event(e, dry: dry, screen: reader.last, spot: spot) }
        } }
      })
    await loop.handle(heard)
  }

  private func event(_ e: TalkEvent, dry: Bool, screen: Screen?, spot: CGRect?) {
    switch e {
    case .said(let t), .finished(let t), .failed(let t): if !talk.isEmpty { talk[talk.count - 1].outcome = t }; talkedAt = Date()
    default: break
    }
    defer { if let spot { hud.companion.fly(to: spot) } }
    switch e {
    case .asking: break                                        // confirm() shows the question
    case .thinking: hud.show(.thinking)
    case .acting(let a): if let t = describe(a, screen: screen, dryRun: dry) { hud.show(.doing(t)) }
    case .said(let t), .finished(let t):
      hud.show(.answer(t))
      if t != lastSaid, prefs.speak { speaker.speak(t) }   // the same answer comes twice: say it once
      lastSaid = t
    case .failed(let m): hud.show(.error(m, nextStep(for: m)))
    case .stopped: hud.show(.answer("Stopped."))
    }
  }

  private func fail(_ message: String) {
    hud.show(.error(message, nextStep(for: message)))
    status("Ready")
  }

  private func stopRunning() {
    generation += 1
    working = false
    running?.cancel(); running = nil
    listener?.cancel(); listener = nil
    answering?.cancel(); answering = nil
    speaker.stop()
    hud.answer(false)
  }

  /// Esc twice: stop the work, the voice and any question.
  private func stopAll() {
    // Esc twice is common in editors: with nothing going on, stay out of the way.
    guard working || remote.isOn || listener != nil || answering != nil || speaker.isSpeaking else { return }
    remote.stop()
    stopRunning()
    hud.show(.answer("Stopped."))
    status("Ready")
  }

  // MARK: Menu

  private func buildMenu() {
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = menuBarImage()
    item.button?.setAccessibilityLabel("Flisk Control")
    let m = NSMenu()
    m.delegate = self
    statusLine.isEnabled = false
    m.addItem(statusLine)
    let hint = NSMenuItem(title: Words.hotkey, action: nil, keyEquivalent: "")
    hint.isEnabled = false
    m.addItem(hint)
    m.addItem(link("Type a request...", #selector(typeRequest), ""))
    m.addItem(link("Stop", #selector(stopFromMenu), ""))
    m.addItem(.separator())
    dryItem.target = self
    m.addItem(dryItem)
    remoteItem.target = self
    m.addItem(remoteItem)
    m.addItem(link("Settings...", #selector(openSettings), ","))
    m.addItem(link("What leaves this Mac", #selector(showPrivacy), ""))
    m.addItem(link("Show what the AI gets", #selector(showScreenText), ""))
    m.addItem(.separator())
    m.addItem(link("Quit Flisk Control", #selector(quit), "q"))
    item.menu = m
  }

  private func link(_ title: String, _ sel: Selector, _ key: String) -> NSMenuItem {
    let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
    i.target = self
    return i
  }

  private func status(_ s: String) { statusLine.title = s }

  func menuNeedsUpdate(_ menu: NSMenu) {
    dryItem.state = prefs.dryRun ? .on : .off
    remoteItem.title = remote.isOn ? "Stop remote control" : "Let someone control this Mac..."
  }

  @objc private func stopFromMenu() { stopAll() }
  @objc private func toggleRemote() {
    if remote.isOn { remote.stop(); return }
    // Without this permission a session could do nothing: ask for it first.
    if !Permissions.accessibility(ask: true) { hud.show(.error("Accessibility is off.", nextStep(for: "accessibility"))); return }
    remote.start()
  }
  @objc private func toggleDry() { prefs.dryRun.toggle() }
  @objc private func quit() { remote.stop(); stopRunning(); NSApp.terminate(nil) }
  private func openWelcome() { open("first", "Welcome to Flisk Control") { FirstRunView(prefs: self.prefs) { self.close("first") } } }
  @objc private func openSettings() { open("settings", "Flisk Control Settings") { SettingsView(prefs: self.prefs) { [weak self] in if self?.remote.isOn == false { self?.toggleRemote() } } } }
  @objc private func showPrivacy() {
    NSApp.activate(ignoringOtherApps: true)
    let a = NSAlert()
    a.messageText = "What leaves this Mac"
    a.informativeText = Words.leaves + "\n\n" + Words.stays
    a.addButton(withTitle: "OK")
    a.runModal()
  }

  /// The front window as the AI would get it, made by the same function that builds the request. Sends nothing.
  @objc private func showScreenText() {
    if !Permissions.accessibility(ask: true) { hud.show(.error("Accessibility is off.", nextStep(for: "accessibility"))); return }
    Task { @MainActor in
      do {
        let text = renderScreen(try await AXScreenReader().read())
        windows["screen"]?.close(); windows["screen"] = nil      // always a fresh look
        open("screen", "What the AI gets") { ScreenTextView(text: text) }
      } catch {
        let why = (error as? TalkError)?.message ?? "I cannot see the screen."
        hud.show(.error(why, nextStep(for: why)))
      }
    }
  }

  // MARK: Windows

  private func open<V: View>(_ id: String, _ title: String, _ content: () -> V) {
    NSApp.activate(ignoringOtherApps: true)
    if let w = windows[id] { w.makeKeyAndOrderFront(nil); return }
    let w = NSWindow(contentViewController: NSHostingController(rootView: content()))
    w.title = title
    w.styleMask = [.titled, .closable]
    w.titlebarAppearsTransparent = true
    w.titleVisibility = .hidden
    w.appearance = NSAppearance(named: .aqua)
    w.backgroundColor = NSColor(Theme.bg)
    w.isReleasedWhenClosed = false
    w.center()
    windows[id] = w
    w.makeKeyAndOrderFront(nil)
  }

  private func close(_ id: String) { windows[id]?.close() }
}

/// Which control an action is about: nothing for actions with no place, id nil for the focused one.
private func place(of a: Action) -> (id: Int?, Void)? {
  switch a {
  case .click(let id): return (id, ())
  case .type(_, let into): return (into, ())
  case .press, .scroll: return (nil, ())
  default: return nil
  }
}
