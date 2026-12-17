// When the person has finished speaking, and why nothing was heard.
import Foundation

/// Why listening ended without words.
public enum Deaf: Equatable, Sendable {
  case quiet, dictationOff, failed(String)

  /// Apple's recognizer works only while Siri or Dictation is on, even offline. With both off it accepts the sound and then answers with error 201.
  public static func why(_ e: NSError) -> Deaf {
    if e.code == 201 || e.localizedDescription.localizedCaseInsensitiveContains("dictation") { return .dictationOff }
    if e.domain == "kAFAssistantErrorDomain", e.code == 1110 { return .quiet }   // no speech detected
    return .failed(e.localizedDescription)
  }
}

/// Knows when the person is done: they said something and then paused. Says so too when nobody speaks for a while.
@MainActor public final class Turn {
  private let pause: TimeInterval, quick: TimeInterval, patience: TimeInterval
  private let done: @MainActor (String) -> Void, quiet: @MainActor () -> Void
  private var last = "", timer: DispatchWorkItem?
  /// quick: the shorter pause after a complete simple command such as "scroll down".
  public init(pause: TimeInterval = 0.9, quick: TimeInterval = 0.4, patience: TimeInterval = 20, done: @escaping @MainActor (String) -> Void, quiet: @escaping @MainActor () -> Void) {
    self.pause = pause; self.quick = quick; self.patience = patience; self.done = done; self.quiet = quiet
    arm(patience) { quiet() }
  }
  public func heard(_ t: String) {
    let t = t.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !t.isEmpty, t != last else { return }
    last = t; arm(isWholeCommand(t) ? quick : pause) { [weak self] in self?.finish() }
  }
  public func finish() { end(); if last.isEmpty { quiet() } else { done(last) } }
  public func end() { timer?.cancel(); timer = nil }
  private func arm(_ s: TimeInterval, _ f: @escaping @MainActor () -> Void) {
    timer?.cancel()
    let w = DispatchWorkItem { MainActor.assumeIsolated { f() } }
    timer = w; DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: w)
  }
}
