// A picture of the one window that was read last. Used only in a remote session where the person ticked pictures.
import AppKit
import ScreenCaptureKit
import TalkCore

extension AXScreenReader {
  public func picture() async throws -> Data {
    guard CGPreflightScreenCaptureAccess() else {
      CGRequestScreenCaptureAccess()                 // macOS shows its own question the first time
      throw TalkError("macOS has not allowed Screen Recording for Flisk Control yet. The person can turn it on in System Settings, Privacy & Security.")
    }
    let pid = readPID, frame = windowFrame ?? .zero
    let all = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    func off(_ f: CGRect) -> CGFloat { abs(f.minX - frame.minX) + abs(f.minY - frame.minY) + abs(f.width - frame.width) + abs(f.height - frame.height) }
    // The read window itself, never another one of the same app: that one could show something the person did not expect.
    guard let w = all.windows.filter({ $0.owningApplication?.processID == pid }).min(by: { off($0.frame) < off($1.frame) }), off(w.frame) < 40 else {
      throw TalkError("I cannot find that window for a picture.")
    }
    let scale = min(1, 1400 / max(w.frame.width, w.frame.height, 1))
    let config = SCStreamConfiguration()
    config.width = max(1, Int(w.frame.width * scale)); config.height = max(1, Int(w.frame.height * scale))
    config.showsCursor = false
    let image = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: config)
    guard let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.6]) else {
      throw TalkError("The picture could not be made.")
    }
    return jpeg
  }
}
