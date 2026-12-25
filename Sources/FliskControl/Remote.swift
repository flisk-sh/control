// Remote sessions in the app: the code, the Allow window and the bar that stays on screen while someone else controls this Mac.
// The rules are in TalkCore/Remote.swift; the choices are explained in docs/adr.
import SwiftUI
import AppKit
import TalkCore
import TalkMac

enum RemoteState: Equatable {
  case off
  case waiting(String)                    // the code
  case asking(String)                     // who asks
  case active(String, Date)               // who, and until when
}

@MainActor final class Remote: ObservableObject {
  static let relay = URL(string: "https://control.flisk.si")!
  private static let codeLife: TimeInterval = 600, askLife: TimeInterval = 60

  @Published private(set) var state = RemoteState.off
  @Published private(set) var connected = false
  private let confirm: (String) async -> Bool, dropQuestion: () -> Void, doing: (String) -> Void, isDry: () -> Bool
  private var link: RemoteLink?, desk: RemoteDesk?
  private var code = ""
  private var pending: CheckedContinuation<RemoteAnswer, Never>?
  private var limit: Task<Void, Never>?, askLimit: Task<Void, Never>?
  private var watchers: [(NotificationCenter, NSObjectProtocol)] = []
  private var round = 0                   // events from an older session are dropped
  private let panel: NSPanel

  /// `confirm` shows a question, `dropQuestion` answers an open one with No, `doing` shows a step.
  init(confirm: @escaping (String) async -> Bool, dropQuestion: @escaping () -> Void, doing: @escaping (String) -> Void, isDry: @escaping () -> Bool) {
    self.confirm = confirm; self.dropQuestion = dropQuestion; self.doing = doing; self.isDry = isDry
    panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
    panel.level = .statusBar
    panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
  }

  var isOn: Bool { state != .off }

  func start() {
    if isOn { return }
    round += 1
    let mine = round, secret = RemoteCode(), ax = AXScreenReader()
    code = secret.text
    let desk = RemoteDesk(code: secret, reader: ax, runner: MacActionRunner(reader: ax), host: RemoteBridge(self, mine, ax),
                          dryRun: { [weak self] in await MainActor.run { self?.isDry() ?? true } })
    let link = RemoteLink(relay: Self.relay, room: secret.room, onAsk: { await desk.handle($0) },
                          onState: { [weak self] up in Task { @MainActor in if self?.round == mine { self?.connected = up } } })
    self.desk = desk; self.link = link
    show(.waiting(code))
    end(after: Self.codeLife, mine)
    link.start()
    // Nobody is watching a locked or sleeping Mac, so the session does not go on there.
    watch(NSWorkspace.shared.notificationCenter, NSWorkspace.willSleepNotification)
    watch(NSWorkspace.shared.notificationCenter, NSWorkspace.sessionDidResignActiveNotification)
    watch(DistributedNotificationCenter.default(), Notification.Name("com.apple.screenIsLocked"))
  }

  /// Stop works at once: the desk refuses everything from here on, and an open question becomes No.
  func stop() {
    guard isOn else { return }
    round += 1
    let old = (desk, link)
    Task { await old.0?.end() }
    old.1?.stop()
    if case .active(let who, _) = state { RemoteLog.add("the session with \(who) ended") }
    settle(.no); dropQuestion()
    limit?.cancel(); limit = nil
    for (c, w) in watchers { c.removeObserver(w) }
    watchers = []; desk = nil; link = nil; code = ""; connected = false
    show(.off)
  }

  private func watch(_ center: NotificationCenter, _ name: Notification.Name) {
    watchers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
      MainActor.assumeIsolated { self?.stop() }
    }))
  }
  private func end(after seconds: TimeInterval, _ mine: Int) {
    limit?.cancel()
    limit = Task { [weak self] in
      try? await Task.sleep(for: .seconds(seconds))
      if !Task.isCancelled, self?.round == mine { self?.stop() }
    }
  }

  // MARK: from the desk

  fileprivate func allow(_ who: String, _ mine: Int) async -> RemoteAnswer {
    guard round == mine, pending == nil else { return .no }
    show(.asking(who))
    NSSound.beep()
    askLimit = Task { [weak self] in
      try? await Task.sleep(for: .seconds(Self.askLife))
      if !Task.isCancelled { self?.settle(.silence) }
    }
    let answer: RemoteAnswer = await withCheckedContinuation { (c: CheckedContinuation<RemoteAnswer, Never>) in pending = c }
    guard round == mine else { return .no }
    switch answer {
    case .allow(let g):
      let until = Date().addingTimeInterval(Double(g.minutes) * 60)
      show(.active(who, until)); end(after: Double(g.minutes) * 60, mine)
    case .silence: show(.waiting(code))
    case .no: break                       // the desk ends the session
    }
    return answer
  }
  func settle(_ a: RemoteAnswer) {
    askLimit?.cancel(); askLimit = nil
    let p = pending; pending = nil
    p?.resume(returning: a)
  }
  fileprivate func question(_ q: String, _ mine: Int) async -> Bool {
    guard round == mine else { return false }
    let yes = await confirm(q)
    return yes && round == mine            // Stop may have come first
  }
  fileprivate func step(_ words: String, _ mine: Int) { if round == mine { doing(words) } }
  /// The other side ended it. Wait a moment so its last answer still goes out.
  fileprivate func ended(_ mine: Int) {
    Task { try? await Task.sleep(for: .milliseconds(400)); if round == mine { stop() } }
  }

  // MARK: the panel

  private func show(_ s: RemoteState) {
    state = s
    if s == .off { panel.orderOut(nil); return }
    // A new view for each state, so the choices in the Allow window always start at the careful ones.
    let host = NSHostingView(rootView: RemoteView(remote: self))
    panel.contentView = host
    host.layoutSubtreeIfNeeded()
    let size = host.fittingSize
    if let f = NSScreen.main?.visibleFrame {
      panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height - 12, width: size.width, height: size.height), display: true)
    }
    panel.orderFrontRegardless()
    let words: String
    switch s {
    case .asking(let who): words = "\(who) wants to control this Mac."
    case .active(let who, _): words = "\(who) controls this Mac now."
    default: return
    }
    NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                         userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
  }
}

/// Carries calls from the desk to the main thread.
private final class RemoteBridge: RemoteHost, @unchecked Sendable {
  private weak var remote: Remote?
  private let round: Int, ax: AXScreenReader
  @MainActor init(_ remote: Remote, _ round: Int, _ ax: AXScreenReader) { self.remote = remote; self.round = round; self.ax = ax }
  func allow(_ name: String) async -> RemoteAnswer { await remote?.allow(name, round) ?? .no }
  func confirm(_ question: String) async -> Bool { await remote?.question(question, round) ?? false }
  func acting(_ action: Action, on screen: Screen) {
    guard let words = describe(action, screen: screen, dryRun: false) else { return }
    Task { @MainActor [remote, round] in remote?.step(words, round) }
  }
  func picture() async throws -> Data { try await ax.picture() }
  func save(_ name: String, _ data: Data) async throws -> String { try RemoteFiles.save(name, data) }
  func log(_ line: String) { RemoteLog.add(line) }
  func ended() { Task { @MainActor [remote, round] in remote?.ended(round) } }
}

enum RemoteFiles {
  /// Into Downloads, never over another file, and marked as downloaded so that macOS checks it before it can run.
  static func save(_ name: String, _ data: Data) throws -> String {
    guard let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { throw TalkError("I cannot find the Downloads folder.") }
    let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
    for n in 1...99 {
      let file = n == 1 ? name : "\(base) \(n)" + (ext.isEmpty ? "" : ".\(ext)")
      let path = dir.appendingPathComponent(file).path
      let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
      if fd < 0 { if errno == EEXIST { continue }; throw TalkError("macOS did not let me save in Downloads.") }
      let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
      let mark = Array("0081;\(String(Int(Date().timeIntervalSince1970), radix: 16));Flisk Control;".utf8)
      guard fsetxattr(fd, "com.apple.quarantine", mark, mark.count, 0, 0) == 0 else { throw TalkError("The file could not be marked as downloaded, so it was left empty.") }
      do { try handle.write(contentsOf: data) } catch { throw TalkError("The file could not be written.") }
      return file
    }
    throw TalkError("Downloads already has many files with that name.")
  }
}

/// What was done in remote sessions, one line each, only on this Mac.
enum RemoteLog {
  static let url = KeyStore.dir.appendingPathComponent("remote.log")
  private static let queue = DispatchQueue(label: "remote-log")
  static func add(_ line: String) {
    let text = "\(ISO8601DateFormatter().string(from: Date())) \(line.replacingOccurrences(of: "\n", with: " "))\n"
    queue.async {
      try? FileManager.default.createDirectory(at: KeyStore.dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      let fd = open(url.path, O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW, 0o600)
      guard fd >= 0 else { return }
      let bytes = Array(text.utf8)
      _ = write(fd, bytes, bytes.count)
      close(fd)
    }
  }
}

struct RemoteView: View {
  @ObservedObject var remote: Remote
  @State private var free = false
  @State private var pictures = false
  @State private var minutes = 30
  @State private var copied = false

  var body: some View {
    Group {
      switch remote.state {
      case .off: EmptyView()
      case .waiting(let code): waiting(code)
      case .asking(let who): asking(who)
      case .active(let who, let until): active(who, until)
      }
    }
    .background(Theme.surface)
    .environment(\.colorScheme, .light).tint(Theme.green)
    .clipShape(RoundedRectangle(cornerRadius: 22))
    .overlay(RoundedRectangle(cornerRadius: 22).stroke(remoteIsActive ? Theme.warn : Theme.hairline, lineWidth: remoteIsActive ? 2 : 1))
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Remote control")
  }
  private var remoteIsActive: Bool { if case .active = remote.state { return true }; return false }

  private func waiting(_ code: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Let someone control this Mac").font(Theme.heading(16)).foregroundColor(Theme.ink)
      Text(code).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundColor(Theme.ink).textSelection(.enabled)
      small("Give this code only to someone you trust, such as your own Claude. It works once, for 10 minutes, and you still have to press Allow.")
      small(remote.connected ? "Ready. Waiting for them to connect." : "Connecting to control.flisk.si...")
      HStack {
        Spacer()
        Button("Cancel") { remote.stop() }.buttonStyle(SecondaryButton())
        Button(copied ? "Copied" : "Copy code") {
          NSPasteboard.general.clearContents()
          copied = NSPasteboard.general.setString(code, forType: .string)
        }.buttonStyle(PrimaryButton())
      }
    }.padding(18).frame(width: 440, alignment: .leading)
  }

  private func asking(_ who: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("\(who) wants to control this Mac").font(Theme.heading(16)).foregroundColor(Theme.ink)
      small("They will read the text in the front window, click, type, open apps and save files in Downloads. Password fields stay hidden.")
      Picker("For", selection: $minutes) { Text("30 minutes").tag(30); Text("2 hours").tag(120); Text("8 hours").tag(480) }
        .pickerStyle(.segmented).font(Theme.body(13))
      Toggle("Do not ask me before risky steps", isOn: $free).toggleStyle(.checkbox).font(Theme.body(13)).foregroundColor(Theme.ink)
      if free { small("They can then send, delete and buy without asking. Terminal, settings and password apps still ask.") }
      Toggle("Also send pictures of the front window", isOn: $pictures).toggleStyle(.checkbox).font(Theme.body(13)).foregroundColor(Theme.ink)
      HStack {
        Spacer()
        Button("No") { remote.settle(.no) }.buttonStyle(SecondaryButton())
        Button("Allow") { remote.settle(.allow(RemoteGrant(free: free, pictures: pictures, minutes: minutes))) }.buttonStyle(PrimaryButton())
      }
    }.padding(18).frame(width: 440, height: 290, alignment: .topLeading)
  }

  private func active(_ who: String, _ until: Date) -> some View {
    HStack(spacing: 10) {
      Circle().fill(Theme.warn).frame(width: 10, height: 10).accessibilityHidden(true)
      Text("\(who) controls this Mac").font(Theme.heading(13)).foregroundColor(Theme.ink).lineLimit(1)
      TimelineView(.periodic(from: .now, by: 20)) { t in
        Text("\(max(1, Int((until.timeIntervalSince(t.date) / 60).rounded(.up)))) min left").font(Theme.body(12)).foregroundColor(Theme.muted).monospacedDigit()
      }
      if !remote.connected { Text("reconnecting").font(Theme.body(12)).foregroundColor(Theme.warn) }
      Spacer(minLength: 8)
      Button("Stop") { remote.stop() }.buttonStyle(PrimaryButton()).accessibilityHint("Ends the remote session at once.")
    }.padding(.horizontal, 16).padding(.vertical, 10).frame(width: 440)
  }

  private func small(_ s: String) -> some View {
    Text(s).font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
  }
}

// MARK: test

#if TESTING
nonisolated(unsafe) private var testLink: RemoteLink?   // keeps it alive
/// FliskControl --remote-test URL: the real desk and link with questions on stdin, for scripts/remote-e2e.sh.
func runRemoteTest(_ relay: String) -> Never {
  final class Host: RemoteHost, @unchecked Sendable {
    func allow(_ name: String) async -> RemoteAnswer {
      print("allow: \(name)?"); fflush(stdout)
      return readLine() == "y" ? .allow(RemoteGrant(free: false, pictures: false, minutes: 5)) : .no
    }
    func confirm(_ q: String) async -> Bool { print("confirm: \(q)"); fflush(stdout); return readLine() == "y" }
    func acting(_ action: Action, on screen: Screen) {}
    func picture() async throws -> Data { throw TalkError("No pictures in the test.") }
    func save(_ name: String, _ data: Data) async throws -> String { try RemoteFiles.save(name, data) }
    func log(_ line: String) { print("log: \(line)"); fflush(stdout) }
    func ended() { DispatchQueue.global().asyncAfter(deadline: .now() + 1) { exit(0) } }
  }
  guard let url = URL(string: relay) else { print("failed: not an address"); exit(1) }
  let code = RemoteCode(), ax = AXScreenReader()
  let desk = RemoteDesk(code: code, reader: ax, runner: MacActionRunner(reader: ax), host: Host())
  let link = RemoteLink(relay: url, room: code.room, onAsk: { await desk.handle($0) }, onState: { print("connected: \($0)"); fflush(stdout) })
  print("code: \(code.text)"); fflush(stdout)
  link.start()
  testLink = link
  dispatchMain()
}
#endif
