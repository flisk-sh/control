// Says short answers out loud, in the language of the text.
import AVFoundation
import NaturalLanguage

@MainActor
public final class Speaker {
  private let synth = AVSpeechSynthesizer()
  public init() {}
  public var isSpeaking: Bool { synth.isSpeaking }

  public func speak(_ text: String) {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty else { return }
    stop()
    let u = AVSpeechUtterance(string: t)
    u.voice = Self.voice(for: t)
    synth.speak(u)
  }

  public func stop() { if synth.isSpeaking { synth.stopSpeaking(at: .immediate) } }

  private static func voice(for text: String) -> AVSpeechSynthesisVoice? {
    let code = NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue.split(separator: "-").first.map(String.init)
    guard let code else { return AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode()) }
    let match = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.lowercased().hasPrefix(code.lowercased()) }
    // Best quality first; otherwise the system picks.
    return match.max { $0.quality.rawValue < $1.quality.rawValue }
  }
}
