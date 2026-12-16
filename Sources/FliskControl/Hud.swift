// The small floating panel at the bottom of the screen. It never takes focus from the app being driven,
// except while it asks a question, so Esc can answer No from the keyboard.
import SwiftUI
import AppKit

enum HudState: Equatable {
  case hidden
  case input                    // the box for typing a request
  case listening(String)
  case thinking
  case doing(String)
  case answer(String)
  case error(String, String)    // what went wrong, what to do next
  case confirm(String)
}

private final class HudPanel: NSPanel {
  var allowKey = false
  var onEscape: () -> Void = {}
  override var canBecomeKey: Bool { allowKey }
  override var canBecomeMain: Bool { false }
  override func cancelOperation(_ sender: Any?) { onEscape() }
}

@MainActor final class Hud: ObservableObject {
  @Published private(set) var state: HudState = .hidden
  @Published private(set) var steps: [String] = []     // what was done for this request, oldest first
  let companion = Companion()
  private var onInput: ((String) -> Void)?
  private let panel: HudPanel
  private var host: NSHostingView<HudView>!
  private var fade: Task<Void, Never>?
  private var timeout: Task<Void, Never>?
  private var pending: CheckedContinuation<Bool, Never>?
  private let reduceMotion = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  init() {
    panel = HudPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 60), styleMask: [.borderless, .nonactivatingPanel],
                     backing: .buffered, defer: true)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.level = .statusBar
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.onEscape = { [weak self] in if self?.state == .input { self?.closeInput() } else { self?.answer(false) } }
    host = NSHostingView(rootView: HudView(hud: self))
    panel.contentView = host
  }

  /// Shows a state. Listening, thinking, doing and questions stay up; answers and errors fade by themselves.
  func show(_ s: HudState) {
    fade?.cancel()
    if state == .input, s != .input { onInput = nil; panel.allowKey = false }
    state = s
    switch s {
    case .listening: steps = []; companion.show(.listening)
    case .thinking: companion.show(.thinking)
    case .doing(let t): steps.append(t); companion.show(.acting)
    case .confirm: companion.show(.asking)
    default: companion.hide()
    }
    let (text, seconds): (String, Double?) = {
      switch s {
      case .hidden: return ("", nil)
      case .input: return ("Type what you want done.", nil)
      case .listening(let w): return (w.isEmpty ? "Listening" : "Listening. " + w, nil)
      case .thinking: return ("Thinking", nil)
      case .doing(let t): return (t, nil)
      case .answer(let t): return (t, max(4, min(12, Double(t.count) / 15)))
      case .error(let t, let n): return ("\(t) \(n)", 9)
      case .confirm(let q): return ("Question. \(q) Choose No or Yes.", nil)
      }
    }()
    if case .hidden = s { close(); return }
    place()
    panel.alphaValue = 1
    if !panel.isVisible { panel.orderFrontRegardless() }
    if case .listening(let w) = s, !w.isEmpty { /* live words change fast: do not announce each one */ } else {
      NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                           userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    if let seconds {
      fade = Task { [weak self] in
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        if !Task.isCancelled { self?.fadeOut() }
      }
    }
  }

  func hide() { fade?.cancel(); state = .hidden; companion.hide(); close() }

  /// Opens the box for typing a request. The app being driven stays the active app.
  func askText(_ done: @escaping (String) -> Void) {
    answer(false)
    steps = []
    panel.allowKey = true
    show(.input)
    onInput = done
    panel.makeKey()
  }
  fileprivate func submit(_ text: String) {
    let words = text.trimmingCharacters(in: .whitespacesAndNewlines), done = onInput
    closeInput()
    if !words.isEmpty { done?(words) }
  }
  private func closeInput() { onInput = nil; panel.allowKey = false; hide() }

  /// Asks a question. No is the default, Esc and a timeout both mean No, and Return never means Yes.
  func confirm(_ question: String) async -> Bool {
    answer(false)
    return await withTaskCancellationHandler {
      await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
        pending = c
        panel.allowKey = true
        show(.confirm(question))
        panel.makeKey()
        timeout = Task { [weak self] in
          try? await Task.sleep(nanoseconds: 30_000_000_000)
          if !Task.isCancelled { self?.answer(false) }
        }
      }
    } onCancel: {
      Task { @MainActor [weak self] in self?.answer(false) }
    }
  }

  func answer(_ yes: Bool) {
    timeout?.cancel(); timeout = nil
    panel.allowKey = false
    guard let c = pending else { return }
    pending = nil
    if case .confirm = state { hide() }
    c.resume(returning: yes)
  }

  private func fadeOut() {
    guard panel.isVisible else { return }
    if reduceMotion() { hide(); return }
    NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; panel.animator().alphaValue = 0 },
                                         completionHandler: { [weak self] in
      // A newer show() cancels `fade`; only hide when nothing replaced this message.
      Task { @MainActor in if let self, self.fade?.isCancelled == false { self.hide() } }
    })
  }

  private func close() { panel.orderOut(nil); panel.alphaValue = 1 }

  private func place() {
    host.layoutSubtreeIfNeeded()
    let size = host.fittingSize
    guard let screen = NSScreen.main else { return }
    let f = screen.visibleFrame
    panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.minY + 28, width: size.width, height: size.height), display: true)
  }
}

struct HudView: View {
  @ObservedObject var hud: Hud
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var pulse = false
  @State private var draft = ""
  @FocusState private var typing: Bool

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      icon.frame(width: 22, height: 22)
      VStack(alignment: .leading, spacing: 6) {
        Text(label).font(Theme.heading(12)).foregroundColor(Theme.muted)
        ForEach(Array(past.enumerated()), id: \.offset) { _, s in
          HStack(alignment: .top, spacing: 6) {
            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundColor(Theme.green).padding(.top, 4)
            Text(s).font(Theme.body(13)).foregroundColor(Theme.muted).lineLimit(1)
          }
        }
        content
      }
      Spacer(minLength: 0)
    }
    .padding(18)
    .frame(width: 440, alignment: .leading)
    .background(Theme.surface)
    .environment(\.colorScheme, .light)
    .clipShape(RoundedRectangle(cornerRadius: 22))
    .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.hairline))
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Flisk Control")
  }

  /// The last few finished steps. The one being done now is shown larger, below them.
  private var past: [String] {
    switch hud.state {
    case .doing: return Array(hud.steps.dropLast().suffix(5))
    case .thinking, .confirm, .answer, .error: return Array(hud.steps.suffix(5))
    default: return []
    }
  }

  @ViewBuilder private var icon: some View {
    switch hud.state {
    case .listening:
      Circle().fill(Theme.green).frame(width: 12, height: 12)
        .scaleEffect(reduceMotion ? 1 : (pulse ? 1.5 : 1))
        .opacity(reduceMotion ? 1 : (pulse ? 0.6 : 1))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulse)
        .onAppear { pulse = true }
        .accessibilityLabel("Listening")
    case .error: Image(systemName: "exclamationmark.bubble.fill").font(.system(size: 18)).foregroundColor(Theme.warn).accessibilityLabel("Error")
    case .confirm: Image(systemName: "hand.raised.fill").font(.system(size: 18)).foregroundColor(Mood.asking.color).accessibilityLabel("Question")
    default: BoltMark(size: 20)
    }
  }

  private var label: String {
    switch hud.state {
    case .listening: return "Listening"
    case .input: return "Ask Flisk Control"
    case .thinking: return "Thinking"
    case .doing: return "Working"
    case .answer: return "Done"
    case .error: return "Problem"
    case .confirm: return "Shall I?"
    case .hidden: return ""
    }
  }

  @ViewBuilder private var content: some View {
    switch hud.state {
    case .listening(let w):
      Text(w.isEmpty ? "Say what you want done." : w).font(Theme.body(15)).foregroundColor(w.isEmpty ? Theme.muted : Theme.ink)
        .lineLimit(3).fixedSize(horizontal: false, vertical: true)
    case .input:
      TextField("What should I do?", text: $draft).textFieldStyle(.plain).font(Theme.body(15)).foregroundColor(Theme.ink)
        .focused($typing).onAppear { draft = ""; typing = true }
        .onSubmit { hud.submit(draft) }
    case .thinking: Text("Working it out...").font(Theme.body(15)).foregroundColor(Theme.ink)
    case .doing(let t), .answer(let t):
      Text(t).font(Theme.body(15)).foregroundColor(Theme.ink).lineLimit(6).fixedSize(horizontal: false, vertical: true)
    case .error(let t, let n):
      Text(t).font(Theme.body(15)).foregroundColor(Theme.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
      Text(n).font(Theme.body(13)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
    case .confirm(let q):
      Text(q).font(Theme.body(15)).foregroundColor(Theme.ink).lineLimit(5).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        Spacer()
        // Return and Esc both mean No. Yes has no key at all.
        Button("No") { hud.answer(false) }.buttonStyle(SecondaryButton()).keyboardShortcut(.defaultAction)
          .accessibilityHint("Do not do it. Escape also means No.")
        Button("Yes") { hud.answer(true) }.buttonStyle(PrimaryButton())
      }.padding(.top, 4)
    case .hidden: EmptyView()
    }
  }
}
