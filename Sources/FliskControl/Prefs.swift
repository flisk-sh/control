// Settings and keys. A key is only ever sent to the provider it was saved for.
import Foundation
import Speech
import TalkCore

enum BrainKind: String, CaseIterable {
  case flisk, claude, ollama
  var title: String {
    switch self {
    case .flisk: return "Flisk free AI"
    case .claude: return "Claude, with your own key"
    case .ollama: return "On this Mac, with Ollama"
    }
  }
}

enum KeyStore {
  static let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".flisk-control")
  static let codeKey = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".flisk-code/key")

  static func url(_ kind: BrainKind) -> URL? {
    switch kind {
    case .flisk: return dir.appendingPathComponent("key")
    case .claude: return dir.appendingPathComponent("claude-key")
    case .ollama: return nil
    }
  }
  static func read(_ kind: BrainKind) -> String {
    guard let u = url(kind), let s = try? String(contentsOf: u, encoding: .utf8) else { return "" }
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  static func has(_ kind: BrainKind) -> Bool { !read(kind).isEmpty }
  /// Only checks that the file is there. It is read when the person presses the button.
  static var codeKeyExists: Bool { FileManager.default.fileExists(atPath: codeKey.path) }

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

  static func useCodeKey() throws {
    guard let s = try? String(contentsOf: codeKey, encoding: .utf8), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else { throw TalkError("The Flisk Code key could not be read.") }
    try write(.flisk, s)
  }
}

@MainActor final class Prefs: ObservableObject {
  static let shared = Prefs()
  static let claudeURL = URL(string: "https://api.anthropic.com")!
  static let claudeModel = "claude-haiku-5-5"
  static let ollamaURL = URL(string: "http://127.0.0.1:11434")!
  private let d = UserDefaults.standard

  @Published var brain: BrainKind { didSet { d.set(brain.rawValue, forKey: "brain") } }
  @Published var ollamaModel: String { didSet { d.set(ollamaModel, forKey: "ollamaModel") } }
  @Published var speak: Bool { didSet { d.set(speak, forKey: "speak") } }
  @Published var dryRun: Bool { didSet { d.set(dryRun, forKey: "dryRun") } }
  @Published var localeID: String { didSet { d.set(localeID, forKey: "locale") } }
  @Published var firstRunDone: Bool { didSet { d.set(firstRunDone, forKey: "firstRunDone") } }

  private init() {
    brain = BrainKind(rawValue: d.string(forKey: "brain") ?? "") ?? .flisk
    ollamaModel = d.string(forKey: "ollamaModel") ?? ""
    speak = d.bool(forKey: "speak")                                  // off until asked for
    dryRun = d.object(forKey: "dryRun") as? Bool ?? false            // off: what you say happens. Risky steps still ask first
    firstRunDone = d.bool(forKey: "firstRunDone")
    let supported = Set(SFSpeechRecognizer.supportedLocales().map(\.identifier))
    let current = Locale.current.identifier
    localeID = d.string(forKey: "locale") ?? (supported.contains(current) ? current : "en_US")
  }

  var locale: Locale { Locale(identifier: localeID) }

  /// Reads only the key of the chosen brain. Failure text is plain and says what to do.
  func config() -> Result<BrainConfig, TalkError> {
    switch brain {
    case .flisk:
      let key = KeyStore.read(.flisk)
      // No key: the free AI still works, with a smaller share a day.
      return .success(BrainConfig(baseURL: key.isEmpty ? BrainConfig.fliskGuestURL : BrainConfig.fliskBaseURL, model: BrainConfig.fliskModel, key: key))
    case .claude:
      let key = KeyStore.read(.claude)
      if key.isEmpty { return .failure(TalkError("Add your Claude key in Settings to use Claude. Simple commands still work.")) }
      return .success(BrainConfig(baseURL: Prefs.claudeURL, model: Prefs.claudeModel, key: key))
    case .ollama:
      let model = ollamaModel.trimmingCharacters(in: .whitespaces)
      if model.isEmpty { return .failure(TalkError("Type the Ollama model name in Settings. Simple commands still work.")) }
      return .success(BrainConfig(baseURL: Prefs.ollamaURL, model: model, key: ""))
    }
  }
}
