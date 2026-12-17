// The pieces shared by the first run window and Settings: permissions, the brain, the key field.
import SwiftUI
import AppKit
import AVFoundation
import Speech
import TalkCore
import TalkMac

// MARK: Permissions

enum Grant { case granted, notAsked, denied }

@MainActor final class PermState: ObservableObject {
  @Published var accessibility = Grant.denied
  @Published var microphone = Grant.notAsked
  @Published var speech = Grant.notAsked
  private var accessibilityAsked = false
  private var timer: Timer?

  var all: Bool { accessibility == .granted && microphone == .granted && speech == .granted }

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
    switch SFSpeechRecognizer.authorizationStatus() {
    case .authorized: speech = .granted
    case .notDetermined: speech = .notAsked
    default: speech = .denied
    }
  }

  func fixAccessibility() {
    if accessibilityAsked { Permissions.openSettings(.accessibility) }
    else { accessibilityAsked = true; _ = Permissions.accessibility(ask: true) }
    refresh()
  }
  func fixMicrophone() {
    if microphone == .notAsked { Task { _ = await Permissions.microphone(); refresh() } } else { Permissions.openSettings(.microphone) }
  }
  func fixSpeech() {
    if speech == .notAsked { Task { _ = await Permissions.speech(); refresh() } } else { Permissions.openSettings(.speech) }
  }
}

struct PermissionRows: View {
  @ObservedObject var perms: PermState
  var body: some View {
    VStack(spacing: 8) {
      row("Accessibility", "Lets Flisk Control read the controls in the front window and click them.", perms.accessibility, perms.fixAccessibility)
      row("Microphone", "Lets Flisk Control hear you after you press the keys.", perms.microphone, perms.fixMicrophone)
      row("Speech Recognition", "Turns your voice into words on this Mac.", perms.speech, perms.fixSpeech)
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
  @State private var saved: Bool
  @State private var problem = ""
  init(kind: BrainKind) { self.kind = kind; _saved = State(initialValue: KeyStore.has(kind)) }

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        KeyField(placeholder: saved ? "Key saved. Paste a new one to replace it." : kind == .flisk ? "Key, only if you want more requests" : "Paste your key") { text in
          let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !t.isEmpty else { return }
          do { try KeyStore.write(kind, t); problem = "" } catch { problem = error.localizedDescription }
          saved = KeyStore.has(kind)
        }.frame(height: 24)
        if saved { Button("Remove") { KeyStore.clear(kind); saved = false }.buttonStyle(SecondaryButton()) }
      }
      if !problem.isEmpty { Text(problem).font(Theme.body(12)).foregroundColor(Theme.warn) }
      if kind == .flisk {
        HStack(spacing: 12) {
          Link("Get a free Flisk key", destination: URL(string: "https://inference.flisk.si")!).font(Theme.body(12)).foregroundColor(Theme.accentInk)
          if !saved && KeyStore.codeKeyExists {
            Button("Use the key from Flisk Code") {
              do { try KeyStore.useCodeKey(); saved = true; problem = "" } catch { problem = error.localizedDescription }
            }.buttonStyle(SecondaryButton())
          }
        }
      }
    }
  }
}

// MARK: Brain

struct BrainForm: View {
  @ObservedObject var prefs: Prefs
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      ForEach(BrainKind.allCases, id: \.self) { kind in
        Button { prefs.brain = kind } label: {
          HStack(spacing: 8) {
            Image(systemName: prefs.brain == kind ? "largecircle.fill.circle" : "circle")
              .foregroundColor(prefs.brain == kind ? Theme.accentInk : Theme.muted)
            Text(kind.title).font(Theme.body(13)).foregroundColor(Theme.ink)
            Spacer()
          }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(prefs.brain == kind ? .isSelected : [])
      }
      Group {
        switch prefs.brain {
        case .flisk:
          note("Free and ready, no key needed. A free key gives you more requests a day. Simple commands such as opening an app never use it.")
          KeyRow(kind: .flisk)
        case .claude:
          note("Uses \(Prefs.claudeURL.absoluteString) with the model \(Prefs.claudeModel). Your key goes only there.")
          KeyRow(kind: .claude)
        case .ollama:
          note("Uses Ollama at \(Prefs.ollamaURL.absoluteString) on this Mac. Your words and the control list stay on this Mac.")
          TextField("Model name, for example llama3.2", text: $prefs.ollamaModel).textFieldStyle(.roundedBorder)
            .accessibilityLabel("Ollama model name")
        }
      }
      .padding(.leading, 22)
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
      title("First, three permissions")
      PermissionRows(perms: perms)
      if !perms.all { Text("Each tick turns on by itself once you allow it.").font(Theme.body(12)).foregroundColor(Theme.muted) }
      privacy
    case 1:
      title("Pick the AI")
      BrainForm(prefs: prefs)
      privacy
    default:
      title("Try it")
      Text("Press Control+Option+Space once and say \"open Notes\". Nothing to hold. Dictation must be on in System Settings, Keyboard.").font(Theme.body(14)).foregroundColor(Theme.ink)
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

struct LocaleChoice: Identifiable { let id: String; let name: String; let works: Bool }

struct SettingsView: View {
  @ObservedObject var prefs: Prefs
  @StateObject private var perms = PermState()
  @State private var locales: [LocaleChoice] = []

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        section("AI") { BrainForm(prefs: prefs) }
        section("Talking") {
          Toggle("Speak answers", isOn: $prefs.speak).toggleStyle(.switch).foregroundColor(Theme.ink)
          Toggle("Dry run", isOn: $prefs.dryRun).toggleStyle(.switch).foregroundColor(Theme.ink)
          Text(Words.dryRun).font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        section("Language for listening") {
          Picker("Language", selection: $prefs.localeID) {
            ForEach(locales) { Text($0.works ? "\($0.name) (works now)" : $0.name).tag($0.id) }
          }.labelsHidden()
          Text("Only languages marked \"works now\" are ready on this Mac. Others need to be downloaded in System Settings, Keyboard, Dictation.")
            .font(Theme.body(12)).foregroundColor(Theme.muted).fixedSize(horizontal: false, vertical: true)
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
    .onAppear { perms.start(); loadLocales() }
    .onDisappear { perms.stop() }
  }

  private func section<C: View>(_ name: String, @ViewBuilder _ c: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(name).font(Theme.heading(13)).foregroundColor(Theme.ink)
      c()
    }
  }

  private func loadLocales() {
    var list = SFSpeechRecognizer.supportedLocales().map { l -> LocaleChoice in
      let r = SFSpeechRecognizer(locale: l)
      let works = (r?.isAvailable ?? false) && (r?.supportsOnDeviceRecognition ?? false)
      return LocaleChoice(id: l.identifier, name: Locale.current.localizedString(forIdentifier: l.identifier) ?? l.identifier, works: works)
    }
    list.sort { $0.name < $1.name }
    locales = list
  }
}
