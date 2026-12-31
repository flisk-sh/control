// Settings and keys. A key is only ever sent to the provider it was saved for.
import Foundation
import TalkCore

enum BrainKind: String, CaseIterable {
  case flisk, claudeLogin, claude, openai, openrouter, zen, go, fireworks, bedrock, martllm, ollama
  /// The service behind it, or nil for the two that are programs on this Mac.
  var provider: Provider? {
    switch self {
    case .flisk: return .flisk
    case .claude: return .claude
    case .claudeLogin, .ollama: return nil
    default: return Provider.keyed.first { $0.id == rawValue }
    }
  }
  var title: String {
    switch self {
    case .flisk: return "Flisk free AI"
    case .claudeLogin: return "Claude, signed in on this Mac"
    case .claude: return "Claude, with an API key"
    case .ollama: return "On this Mac, with Ollama"
    default: return (provider?.title ?? rawValue) + ", with your key"
    }
  }
}

enum KeyStore {
  static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".flisk-control")

  static func url(_ kind: BrainKind) -> URL? {
    switch kind {
    case .flisk: return dir.appendingPathComponent("key")
    case .claudeLogin, .ollama: return nil
    default: return dir.appendingPathComponent(kind.rawValue + "-key")
    }
  }
  static func read(_ kind: BrainKind) -> String {
    guard let u = url(kind), let s = try? String(contentsOf: u, encoding: .utf8) else { return "" }
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  static func has(_ kind: BrainKind) -> Bool { !read(kind).isEmpty }
  /// Only checks that the file is there. It is read when the person presses the button.
  static func codeKey(for kind: BrainKind) -> URL? {
    let name: String? = kind == .flisk ? "key" : kind == .fireworks ? "nexus-key" : kind == .go ? "opencode-key" : nil
    return name.map { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".flisk-code/\($0)") }
  }
  static func codeKeyExists(_ kind: BrainKind) -> Bool { codeKey(for: kind).map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

  /// Folder 0700 and file 0600 from the first byte: the file is created with that mode, never widened later.
  static func write(_ kind: BrainKind, _ value: String) throws {
    guard let u = url(kind) else { return }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    chmod(dir.path, 0o700)
    let fd = open(u.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
    guard fd >= 0 else { throw TalkError("Could not save the key in \(dir.path).") }
    defer { close(fd) }
    fchmod(fd, 0o600)
    let bytes = Array(value.trimmingCharacters(in: .whitespacesAndNewlines).utf8)
    guard Darwin.write(fd, bytes, bytes.count) == bytes.count else { throw TalkError("Could not save the key in \(dir.path).") }
  }
  /// There is no delete here: an empty file means no key.
  static func clear(_ kind: BrainKind) { try? write(kind, "") }

  static func useCodeKey(_ kind: BrainKind) throws {
    guard let u = codeKey(for: kind), let s = try? String(contentsOf: u, encoding: .utf8), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { throw TalkError("The Flisk Code key could not be read.") }
    try write(kind, s)
  }
}

@MainActor final class Prefs: ObservableObject {
  static let shared = Prefs()
  static let claudeURL = URL(string: "https://api.anthropic.com")!
  static let ollamaURL = URL(string: "http://127.0.0.1:11434")!
  private let d = UserDefaults.standard

  @Published var brain: BrainKind { didSet { d.set(brain.rawValue, forKey: "brain") } }
  @Published var ollamaModel: String { didSet { d.set(ollamaModel, forKey: "ollamaModel") } }
  @Published var speak: Bool { didSet { d.set(speak, forKey: "speak") } }
  @Published var dryRun: Bool { didSet { d.set(dryRun, forKey: "dryRun") } }
  @Published var firstRunDone: Bool { didSet { d.set(firstRunDone, forKey: "firstRunDone") } }

  private init() {
    brain = BrainKind(rawValue: d.string(forKey: "brain") ?? "") ?? .flisk
    ollamaModel = d.string(forKey: "ollamaModel") ?? ""
    speak = d.bool(forKey: "speak")                                  // off until asked for
    dryRun = d.object(forKey: "dryRun") as? Bool ?? false            // off: what you say happens. Risky steps still ask first
    firstRunDone = d.bool(forKey: "firstRunDone")
  }

  private func usual(_ kind: BrainKind) -> String { (kind == .claudeLogin ? Provider.claudeLoginModels : kind.provider?.models ?? []).first ?? "" }
  /// What the model box shows: exactly what was typed, even nothing, so it can be cleared and typed again.
  func typed(_ kind: BrainKind) -> String { d.string(forKey: "model.\(kind.rawValue)") ?? usual(kind) }
  /// The model to ask: the typed one, or the usual one. Empty when the person has to pick.
  func model(_ kind: BrainKind) -> String {
    let name = typed(kind).trimmingCharacters(in: .whitespaces)
    return name.isEmpty ? usual(kind) : name
  }
  func setModel(_ value: String, for kind: BrainKind) { d.set(value, forKey: "model.\(kind.rawValue)"); objectWillChange.send() }

  /// Keys saved here move to Flisk when there is a Flisk key (ADR 0019). A key leaves this Mac's disk only when Flisk took it.
  static func handOver() async {
    let flisk = KeyStore.read(.flisk)
    if flisk.isEmpty { return }
    for kind in BrainKind.allCases where kind != .flisk {
      let own = KeyStore.read(kind)
      guard let p = kind.provider, !own.isEmpty else { continue }
      if await Accounts.save(p.account, key: own, flisk: flisk), KeyStore.read(kind) == own { KeyStore.clear(kind) }
    }
  }

  /// Reads only the key of the chosen brain. Failure text is plain and says what to do.
  func config() -> Result<BrainConfig, TalkError> {
    let model = model(brain)
    switch brain {
    case .flisk:
      let key = KeyStore.read(.flisk)
      let agent = model == BrainConfig.fliskModel
      // No key: the free AI still works, with a smaller share a day.
      if key.isEmpty && agent { return .success(BrainConfig(baseURL: BrainConfig.fliskGuestURL, model: model, key: "")) }
      if key.isEmpty { return .failure(TalkError("\(model) needs a free Flisk key. Add one in Settings, or pick \(BrainConfig.fliskModel).")) }
      // Only the agent model takes Anthropic Messages; the others are chosen over chat completions.
      return .success(BrainConfig(baseURL: agent ? BrainConfig.fliskBaseURL : URL(string: Provider.flisk.base)!, model: model, key: key, chat: !agent))
    case .claudeLogin: return .success(.claudeLogin(model: model))
    case .claude where !KeyStore.has(.claude) && KeyStore.has(.flisk):
      return .success(BrainConfig(baseURL: Provider.claude.through, model: model, key: KeyStore.read(.flisk), chat: true))
    case .claude:
      let key = KeyStore.read(.claude)
      if key.isEmpty { return .failure(TalkError("Add your Claude key in Settings to use Claude. Simple commands still work.")) }
      return .success(BrainConfig(baseURL: Prefs.claudeURL, model: model, key: key))
    case .ollama:
      let model = ollamaModel.trimmingCharacters(in: .whitespaces)
      if model.isEmpty { return .failure(TalkError("Pick the Ollama model in Settings. Simple commands still work.")) }
      return .success(BrainConfig(baseURL: Prefs.ollamaURL, model: model, key: ""))
    default:
      let key = KeyStore.read(brain)
      guard let p = brain.provider, let base = URL(string: p.base) else { return .failure(TalkError("Pick an AI in Settings.")) }
      if model.isEmpty { return .failure(TalkError("Pick the \(p.title) model in Settings. Simple commands still work.")) }
      let flisk = KeyStore.read(.flisk)
      if key.isEmpty && !flisk.isEmpty { return .success(BrainConfig(baseURL: p.through, model: model, key: flisk, chat: true)) }
      if key.isEmpty { return .failure(TalkError("Add your \(p.title) key in Settings. Simple commands still work.")) }
      return .success(BrainConfig(baseURL: base, model: model, key: key, chat: true))
    }
  }
}
