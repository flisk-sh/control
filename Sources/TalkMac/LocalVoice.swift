// Speech to text on this Mac with tinyasr (ADR 0020). Flisk's Whisper answers while the model is not here yet.
// scripts/tinyasr.sh builds the library. A build without it hears through Flisk only.
import Foundation
import TalkCore
#if canImport(CTinyASR)
import CTinyASR
#endif

public enum LocalVoice {
  /// The language the person speaks, "" for any language through Flisk. Kept in the app's defaults.
  public static var language: String {
    get { UserDefaults.standard.string(forKey: "voiceLanguage") ?? VoicePack.usual() }
    set { UserDefaults.standard.set(newValue, forKey: "voiceLanguage") }
  }

  /// Words from sound: on this Mac when the model is ready, else through Flisk.
  public static func words() -> @Sendable (Data) async throws -> String {
    let lang = language, backup = fliskWords()
    return { sound in
      if let heard = await Model.shared.hear(samples(sound), lang) { return heard }
      return try await backup(sound)
    }
  }

  /// Fetches what is missing for the person's language, with no question, and loads it.
  public static func prepare() {
    let lang = language
    Task.detached(priority: .utility) { await Model.shared.prepare(lang) }
  }

  private static let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".flisk-control/voice")

  /// The unpacked file on disk, fetched first when it is not there.
  private static func file(_ name: String) async -> String? {
    let done = folder.appendingPathComponent(String(name.dropLast(3)))
    if FileManager.default.fileExists(atPath: done.path) { return done.path }
    guard let packed = await VoicePack.fetch(name) else { return nil }
    let zip = folder.appendingPathComponent(name)
    do {
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      try packed.write(to: zip, options: .atomic)
      let gunzip = Process()
      gunzip.executableURL = URL(fileURLWithPath: "/usr/bin/gunzip")
      gunzip.arguments = ["-f", zip.path]
      try gunzip.run(); gunzip.waitUntilExit()
      return gunzip.terminationStatus == 0 && FileManager.default.fileExists(atPath: done.path) ? done.path : nil
    } catch { return nil }
  }

  private actor Model {
    static let shared = Model()
    private var loaded = ""                  // the pack in memory
    private var loading = false
    private var models: OpaquePointer?

    func prepare(_ lang: String) async {
#if canImport(CTinyASR)
      guard let pack = VoicePack.pack(lang), loaded != pack, !loading else { return }
      loading = true; defer { loading = false }
      guard let asr = await LocalVoice.file(pack), let vad = await LocalVoice.file(VoicePack.vad) else { return }
      var why = [CChar](repeating: 0, count: 512)
      guard let made = tinyasr_load_file(asr, vad, &why, why.count) else {
        try? FileManager.default.removeItem(atPath: asr); return                    // broken: fetched again next time
      }
      tinyasr_free(models)
      models = made; loaded = pack
      tinyasr_set_threads(made, UInt32(max(1, min(4, ProcessInfo.processInfo.activeProcessorCount / 2))))
#endif
    }

    /// nil: this Mac cannot hear it now.
    func hear(_ sound: [Float], _ lang: String) -> String? {
#if canImport(CTinyASR)
      guard let pack = VoicePack.pack(lang), loaded == pack, let models else { return nil }
      var why = [CChar](repeating: 0, count: 512)
      guard let file = tinyasr_file_new(models, lang, 0, &why, why.count) else { return nil }
      defer { tinyasr_file_free(file) }
      sound.withUnsafeBufferPointer { tinyasr_file_push(file, $0.baseAddress, $0.count) }
      tinyasr_file_finish(file)
      var heard: [String] = []
      while let json = tinyasr_file_next(file) {
        let list = (try? JSONSerialization.jsonObject(with: Data(String(cString: json).utf8))) as? [[String: Any]] ?? []
        heard += list.compactMap { $0["text"] as? String }
      }
      return heard.joined(separator: " ")
#else
      return nil
#endif
    }
  }
}
