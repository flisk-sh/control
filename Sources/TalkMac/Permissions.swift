// The two permissions Flisk Control needs, and a way to open the right Settings page.
import AppKit
import ApplicationServices
import AVFoundation

public enum Permissions {
  public enum Pane { case accessibility, microphone }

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

  /// Removes Flisk Control's own Accessibility entry. After an update macOS can keep the old copy's entry, which looks
  /// switched on but does not count for the new one. This only takes a permission away; the person turns it on again.
  public static func forgetAccessibility() {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
    p.arguments = ["reset", "Accessibility", Bundle.main.bundleIdentifier ?? "si.flisk.control"]
    if (try? p.run()) != nil { p.waitUntilExit() }
  }

  public static func openSettings(_ pane: Pane) {
    let key = switch pane { case .accessibility: "Accessibility"; case .microphone: "Microphone" }
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(key)") { NSWorkspace.shared.open(url) }
  }
}
