// The three permissions Flisk Control needs, and a way to open the right Settings page.
import AppKit
import ApplicationServices
import AVFoundation
import Speech

public enum Permissions {
  public enum Pane { case accessibility, microphone, speech }

  public static func accessibility(ask: Bool) -> Bool {
    // The literal is the value of kAXTrustedCheckOptionPrompt.
    AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": ask] as CFDictionary)
  }

  public static func microphone() async -> Bool {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: return true
    case .notDetermined: return await AVCaptureDevice.requestAccess(for: .audio)
    default: return false
    }
  }

  public static func speech() async -> Bool {
    switch SFSpeechRecognizer.authorizationStatus() {
    case .authorized: return true
    case .notDetermined:
      return await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
    default: return false
    }
  }

  /// Apple's offline recognizer works only while Dictation (or Siri) is on.
  public static func openDictation() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Dictation") { NSWorkspace.shared.open(url) }
  }

  public static func openSettings(_ pane: Pane) {
    let key = switch pane { case .accessibility: "Accessibility"; case .microphone: "Microphone"; case .speech: "SpeechRecognition" }
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(key)") { NSWorkspace.shared.open(url) }
  }
}
