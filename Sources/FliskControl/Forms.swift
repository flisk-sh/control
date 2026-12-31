// The pieces shared by the first run window and Settings: permissions, the brain, the key field.
import SwiftUI
import AppKit
import AVFoundation
import TalkCore
import TalkMac

// MARK: Permissions

enum Grant { case granted, notAsked, denied }

@MainActor final class PermState: ObservableObject {
  @Published var accessibility = Grant.denied
  @Published var microphone = Grant.notAsked
  private var accessibilityAsked = false
  private var timer: Timer?

  var all: Bool { accessibility == .granted && microphone == .granted }

  /// Live ticks: look again every second. These checks never show a system prompt.
  func start() {
    refresh()
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.refresh() } }
  }
  func stop() { timer?.invalidate(); timer = nil }

  func refresh() {
    accessibility = Permissions.accessibility(ask: false) ? .granted : (accessibilityAsked ? .denied : .notAsked)
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: microphone = .granted
    case .notDetermined: microphone = .notAsked
    default: microphone = .denied
    }
  }

  func fixAccessibility() {
    if accessibilityAsked { Permissions.openSettings(.accessibility) }
    else { accessibilityAsked = true; _ = Permissions.accessibility(ask: true) }
    refresh()
  }
  /// For a switch that is on in System Settings while the tick here stays empty.
  func startAccessibilityAgain() {
    Permissions.forgetAccessibility()
    accessibilityAsked = true
    _ = Permissions.accessibility(ask: true)
    Permissions.openSettings(.accessibility)
    refresh()
  }
  func fixMicrophone() {
    if microphone == .notAsked { Task { _ = await Permissions.microphone(); refresh() } } else { Permissions.openSettings(.microphone) }
  }
}

struct PermissionRows: View {
  @ObservedObject var perms: PermState
  var body: some View {
    VStack(spacing: 8) {
      row("Accessibility", "Lets Flisk Control read the controls in the front window and click them.", perms.accessibility, perms.fixAccessibility)
      if perms.accessibility != .granted {
        HStack {
          Text("Switched on, but no tick here?").font(Theme.body(12)).foregroundColor(Theme.muted)
          Spacer()
          Button("Fix it", action: perms.startAccessibilityAgain).buttonStyle(SecondaryButton())
            .accessibilityLabel("Fix the Accessibility permission")
        }.padding(.horizontal, 14)
      }
      row("Microphone", "Lets Flisk Control hear you after you press the keys.", perms.microphone, perms.fixMicrophone)
    }
  }
  private func row(_ name: String, _ why: String, _ g: Grant, _ fix: @escaping () -> Void) -> some View {
    HStack(alignment: .center, spacing: 10) {
      Image(systemName: g == .granted ? "checkmark.circle.fill" : "circle")
        .foregroundColor(g == .granted ? Theme.green : Theme.muted).font(.system(size: 20))
        .accessibilityLabel(g == .granted ? "Allowed" : "Not allowed yet")
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(Theme.heading(14)).foregroundColor(Theme.ink)
        Text(why).font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
      }
      Spacer()
      if g != .granted {
        Button(g == .denied ? "Open Settings" : "Allow", action: fix).buttonStyle(SecondaryButton())
          .accessibilityLabel(g == .denied ? "Open System Settings for \(name)" : "Allow \(name)")
      }
    }
    .padding(14).background(Theme.surface)
    .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
    .overlay(RoundedRectangle(cornerRadius: Theme.corner).stroke(Theme.hairline))
    .accessibilityElement(children: .combine)
  }
}

// MARK: Key field

/// A secure field. The saved key is never read back into it; typing a new one replaces the old.
struct KeyField: NSViewRepresentable {
  let placeholder: String
  let onChange: (String) -> Void
  func makeNSView(context: Context) -> NSSecureTextField {
    let f = NSSecureTextField()
    f.placeholderString = placeholder
    f.delegate = context.coordinator
    f.bezelStyle = .roundedBezel
    f.setAccessibilityLabel(placeholder)
    return f
  }
  func updateNSView(_ f: NSSecureTextField, context: Context) { context.coordinator.onChange = onChange }
  func makeCoordinator() -> Coordinator { Coordinator(onChange) }
  final class Coordinator: NSObject, NSTextFieldDelegate {
    var onChange: (String) -> Void
    init(_ c: @escaping (String) -> Void) { onChange = c }
    func controlTextDidChange(_ n: Notification) { if let f = n.object as? NSTextField { onChange(f.stringValue) } }
  }
}

struct KeyRow: View {
  let kind: BrainKind
  var changed: () -> Void = {}
  @State private var saved: Bool
  @State private var problem = ""
  init(kind: BrainKind, changed: @escaping () -> Void = {}) { self.kind = kind; self.changed = changed; _saved = State(initialValue: KeyStore.has(kind)) }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        KeyField(placeholder: saved ? "Key saved. Paste a new one to replace it." : kind == .flisk ? "Key, only for more requests and models" : "Paste your key") { text in
          let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !t.isEmpty else { return }
          do { try KeyStore.write(kind, t); problem = "" } catch { problem = error.localizedDescription }
          saved = KeyStore.has(kind); changed()
          if kind != .flisk && saved { Task { try? await Task.sleep(nanoseconds: 1_500_000_000); await Prefs.handOver(); saved = KeyStore.has(kind); changed() } }
        }.frame(height: 24)
        if saved { Button("Remove") { KeyStore.clear(kind); saved = false; changed() }.buttonStyle(SecondaryButton()) }
      }
      if !problem.isEmpty { Text(problem).font(Theme.body(12)).foregroundColor(Theme.warn) }
      HStack(spacing: 12) {
        if let page = kind.provider.flatMap({ URL(string: $0.keyPage) }) {
          Link(kind == .flisk ? "Get a free Flisk key" : "Get a key", destination: page).font(Theme.body(12)).foregroundColor(Theme.accentInk)
        }
        if !saved && KeyStore.codeKeyExists(kind) {
          Button("Use the key from Flisk Code") {
            do { try KeyStore.useCodeKey(kind); saved = true; problem = ""; changed() } catch { problem = error.localizedDescription }
          }.buttonStyle(SecondaryButton())
        }
      }
    }
  }
}

/// Type any model name, or choose one from the list. The list grows with what the service says it has.
struct ModelRow: View {
  let kind: BrainKind
  @ObservedObject var prefs: Prefs
  /// Changes when a key is saved or removed, so the list is asked for again.
  let keys: Int
  @State private var found: [String] = []

  private var suggested: [String] { kind == .claudeLogin ? Provider.claudeLoginModels : kind.provider?.models ?? [] }
  private var all: [String] { suggested + found.filter { !suggested.contains($0) } }
  private var name: Binding<String> {
    kind == .ollama ? $prefs.ollamaModel : Binding(get: { prefs.typed(kind) }, set: { prefs.setModel($0, for: kind) })
  }

  var body: some View {
    HStack(spacing: 8) {
      TextField("Model name", text: name).textFieldStyle(.roundedBorder).accessibilityLabel("Model name")
      Menu("Choose") {
        ForEach(all, id: \.self) { m in Button(m) { name.wrappedValue = m } }
      }.fixedSize().disabled(all.isEmpty)
    }
    .task(id: "\(kind.rawValue) \(keys)") { await load() }
  }

  private func load() async {
    found = []
    try? await Task.sleep(nanoseconds: 800_000_000)   // not for every letter of a key being typed
    if Task.isCancelled || kind == .flisk { return }   // Flisk's own list also names models that cannot plan
    if kind == .ollama { found = await Provider.list(Prefs.ollamaURL.appendingPathComponent("api/tags"), key: ""); return }
    guard let p = kind.provider else { return }
    var key = KeyStore.read(kind)
    var address = p.base
    if key.isEmpty && KeyStore.has(.flisk) { key = KeyStore.read(.flisk); address = p.through.absoluteString }
    guard !key.isEmpty || kind == .openrouter, let url = URL(string: address + "/models") else { return }
    found = await Provider.list(url, key: key)
  }
}

// MARK: Brain

/// Says whether the Claude on this Mac is ready, and what to do when it is not.
struct ClaudeLoginNote: View {
  @State private var state: ClaudeLogin.State?
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Uses the Claude Code on this Mac and the plan you are signed in with. No key. Your words and the text of the front window go to Anthropic. Requests count towards your plan's limits.")
        .font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        Text(line).font(Theme.body(13)).foregroundColor(state == .ready ? Theme.green : Theme.ink).fixedSize(horizontal: false, vertical: true)
        if state == .missing { Link("Get Claude Code", destination: URL(string: "https://claude.com/code")!).font(Theme.body(12)).foregroundColor(Theme.accentInk) }
        if state == .missing || state == .signedOut { Button("Check again") { state = nil; Task { state = await ClaudeLogin.shared.state() } }.buttonStyle(SecondaryButton()) }
      }
    }
    .task { state = await ClaudeLogin.shared.state() }
  }
  private var line: String {
    switch state {
    case nil: return "Looking for Claude..."
    case .ready: return "Claude is signed in and ready."
    case .signedOut: return "Claude is not signed in. Open Terminal, run claude and sign in."
    case .missing: return "Claude Code is not on this Mac."
    }
  }
}

/// Connect or disconnect the account that Flisk keeps (ADR 0019).
struct AccountRow: View {
  let provider: Provider
  var changed: () -> Void
  @State private var problem = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      if !KeyStore.has(.flisk) {
        Text("Add your free Flisk key under Flisk free AI, and Flisk keeps this account for you.").font(Theme.body(12)).foregroundColor(Theme.muted)
      } else {
        HStack(spacing: 8) {
          if provider.signsIn {
            Button("Connect \(provider.title)") {
              Task {
                let flisk = KeyStore.read(.flisk)
                if let page = await Accounts.connectPage(provider.account, flisk: flisk) {
                  problem = ""; NSWorkspace.shared.open(page)
                  if await Accounts.finish(provider.account, flisk: flisk) { problem = "Connected."; changed() }
                } else { problem = "Flisk did not answer. Try again in a moment." }
              }
            }.buttonStyle(PrimaryButton())
          }
          Button("Disconnect") {
            Task {
              problem = await Accounts.remove(provider.account, flisk: KeyStore.read(.flisk)) ? "Disconnected." : "Flisk did not answer. Try again in a moment."
              changed()
            }
          }.buttonStyle(SecondaryButton())
        }
      }
      if !problem.isEmpty { Text(problem).font(Theme.body(12)).foregroundColor(Theme.warn) }
    }
  }
}

struct BrainForm: View {
  @ObservedObject var prefs: Prefs
  @State private var keys = 0
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Picker("AI service", selection: $prefs.brain) {
        ForEach(BrainKind.allCases, id: \.self) { Text($0.title).tag($0) }
      }.pickerStyle(.menu).font(Theme.body(13)).foregroundColor(Theme.ink)
      Group {
        switch prefs.brain {
        case .flisk:
          note("Free and ready, no key needed. A free key gives you more requests a day and the other Flisk models. Simple commands such as opening an app never use it.")
        case .claudeLogin: ClaudeLoginNote()
        case .claude: note("With a Flisk key, Flisk keeps your Claude key and passes your requests on. Without one, your key goes only to \(Prefs.claudeURL.absoluteString).")
        case .ollama:
          note("Uses Ollama at \(Prefs.ollamaURL.absoluteString) on this Mac. If you type, your words and the control list stay on this Mac. When you talk, the sound goes to Flisk to become words.")
        default:
          note("With a Flisk key, Flisk keeps your \(prefs.brain.provider?.title ?? "") account and passes your requests on. Without one, your key goes only to \(prefs.brain.provider?.base ?? ""). When a request needs the AI, your words and the text of the front window go there." + (prefs.brain == .martllm ? " Independent sellers serve MartLLM and may read them." : ""))
        }
        ModelRow(kind: prefs.brain, prefs: prefs, keys: keys).id(prefs.brain)
        if prefs.brain.provider != nil {
          KeyRow(kind: prefs.brain) {
            // Without its key, the other Flisk models cannot be asked: go back to the free one.
            if prefs.brain == .flisk && !KeyStore.has(.flisk) { prefs.setModel(BrainConfig.fliskModel, for: .flisk) }
            keys += 1
          }.id(prefs.brain)
        }
        if prefs.brain != .flisk, let p = prefs.brain.provider { AccountRow(provider: p) { keys += 1 }.id(prefs.brain) }
      }
    }
  }
  private func note(_ s: String) -> some View {
    Text(s).font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
  }
}

// MARK: First run

struct FirstRunView: View {
  @ObservedObject var prefs: Prefs
  @StateObject private var perms = PermState()
  @State private var step = 0
  @State private var details = false
  let finish: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(spacing: 10) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44).accessibilityHidden(true)
        Text("Flisk Control").font(Theme.heading(22)).foregroundColor(Theme.ink)
        Spacer()
        Text("Step \(step + 1) of 3").font(Theme.body(12)).foregroundColor(Theme.muted)
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 12) { content }.frame(maxWidth: .infinity, alignment: .leading)
      }
      HStack {
        if step > 0 { Button("Back") { step -= 1 }.buttonStyle(SecondaryButton()) }
        Spacer()
        if step < 2 { Button("Next") { step += 1 }.buttonStyle(PrimaryButton()) }
        else { Button("Finish") { prefs.firstRunDone = true; finish() }.buttonStyle(PrimaryButton()) }
      }
    }
    .padding(20)
    .frame(width: 520, height: 560)
    .background(Theme.bg)
    .preferredColorScheme(.light).tint(Theme.green)
    .onAppear { perms.start() }
    .onDisappear { perms.stop() }
  }

  @ViewBuilder private var content: some View {
    switch step {
    case 0:
      title("First, two permissions")
      PermissionRows(perms: perms)
      if !perms.all { Text("Each tick turns on by itself once you allow it.").font(Theme.body(12)).foregroundColor(Theme.muted) }
      privacy
    case 1:
      title("Pick the AI")
      BrainForm(prefs: prefs)
      privacy
    default:
      title("Try it")
      Text("Press Control+Option+Space once and say \"open Notes\". Nothing to hold. If that switches your keyboard language, add Command.").font(Theme.body(14)).foregroundColor(Theme.ink)
        .fixedSize(horizontal: false, vertical: true)
      Toggle(isOn: $prefs.dryRun) {
        Text("Dry run").font(Theme.body(13)).foregroundColor(Theme.ink)
      }.toggleStyle(.switch)
      Text(Words.dryRun + " It is off, so what you say really happens. You can change it later from the menu bar icon.")
        .font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func title(_ s: String) -> some View { Text(s).font(Theme.heading(18)).foregroundColor(Theme.ink) }
  private var privacy: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(Words.short).font(Theme.body(13)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
      DisclosureGroup("The details", isExpanded: $details) {
        Text(Words.leaves + " " + Words.stays).font(Theme.body(12)).foregroundColor(Theme.muted)
          .fixedSize(horizontal: false, vertical: true).padding(.top, 4).frame(maxWidth: .infinity, alignment: .leading)
      }.font(Theme.body(12)).foregroundColor(Theme.accentInk)
    }
    .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Theme.raised)
    .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
  }
}

// MARK: Settings

/// Which language this Mac hears by itself (ADR 0020).
struct VoiceRow: View {
  @State private var language = LocalVoice.language
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Picker("I speak", selection: $language) {
        Text("Any language, through Flisk").tag("")
        ForEach(VoicePack.languages, id: \.self) { Text(Locale.current.localizedString(forLanguageCode: $0) ?? $0).tag($0) }
      }.pickerStyle(.menu).font(Theme.body(13)).foregroundColor(Theme.ink)
      Text("A language in this list is heard on this Mac, after a download of about 35 MB that starts by itself. Until it is here, Flisk hears.")
        .font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
    }
    .onChange(of: language) { _, l in LocalVoice.language = l; LocalVoice.prepare() }
  }
}

struct SettingsView: View {
  @ObservedObject var prefs: Prefs
  /// The same as the menu item, for a Mac whose menu bar is full or hides the icon.
  let share: () -> Void
  @StateObject private var perms = PermState()

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        section("Remote control") { Button("Let someone control this Mac...", action: share).buttonStyle(PrimaryButton()) }
        section("AI") { BrainForm(prefs: prefs) }
        section("Talking") {
          VoiceRow()
          Toggle("Speak answers", isOn: $prefs.speak).toggleStyle(.switch).foregroundColor(Theme.ink)
          Toggle("Dry run", isOn: $prefs.dryRun).toggleStyle(.switch).foregroundColor(Theme.ink)
          Text(Words.dryRun).font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        section("Permissions") { PermissionRows(perms: perms) }
        section("What leaves this Mac") {
          Text(Words.leaves + " " + Words.stays).font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
      }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(width: 520, height: 640)
    .background(Theme.bg)
    .preferredColorScheme(.light).tint(Theme.green)
    .onAppear { perms.start() }
    .onDisappear { perms.stop() }
  }

  private func section<C: View>(_ name: String, @ViewBuilder _ c: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(name).font(Theme.heading(13)).foregroundColor(Theme.ink)
      c()
    }
  }
}

// MARK: What the AI gets

struct ScreenTextView: View {
  let text: String
  @State private var copied = false

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("What the AI gets").font(Theme.heading(16)).foregroundColor(Theme.ink)
      Text("This is the window that was in front, as the AI would get it, together with your words and the steps already done. Nothing was sent to show it.")
        .font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
      ScrollView {
        Text(text).font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.ink).textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading).padding(12)
      }.background(Theme.raised).clipShape(RoundedRectangle(cornerRadius: Theme.corner))
      HStack {
        Spacer()
        Button(copied ? "Copied" : "Copy") {
          NSPasteboard.general.clearContents()
          copied = NSPasteboard.general.setString(text, forType: .string)
        }.buttonStyle(PrimaryButton())
      }
    }
    .padding(20).frame(width: 560, height: 520).background(Theme.bg).preferredColorScheme(.light)
  }
}
