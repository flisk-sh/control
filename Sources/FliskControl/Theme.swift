// The look: light mint and white, deep green ink, rounded type and round buttons. Same colours as control.flisk.si.
import SwiftUI
import AppKit

extension Color {
  init(hex: UInt32) {
    self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1)
  }
}

enum Theme {
  static let bg = Color(hex: 0xF4FAF6)
  static let surface = Color.white
  static let raised = Color(hex: 0xE6F3EB)
  static let ink = Color(hex: 0x15302A)
  static let muted = Color(hex: 0x52685F)
  static let hairline = Color(hex: 0xD8E7DE)
  static let accent = Color(hex: 0x137A52)
  static let accentInk = Color(hex: 0x137A52)
  static let warn = Color(hex: 0x9A5B00)
  static let green = Color(hex: 0x1FA870)
  static let corner: CGFloat = 14

  static func heading(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }
  static func body(_ size: CGFloat = 13) -> Font { .system(size: size, design: .rounded) }
}

/// The Flisk bolt, drawn from the same points as resources/flisk-thunder.svg.
struct Bolt: Shape {
  static let points: [(CGFloat, CGFloat)] = [(76, 8), (30, 70), (58, 70), (50, 120), (98, 54), (70, 54)]
  func path(in r: CGRect) -> Path {
    let s = min(r.width, r.height) / 128
    var p = Path()
    for (i, q) in Bolt.points.enumerated() {
      let pt = CGPoint(x: r.minX + q.0 * s, y: r.minY + q.1 * s)
      i == 0 ? p.move(to: pt) : p.addLine(to: pt)
    }
    p.closeSubpath()
    return p
  }
}

struct BoltMark: View {
  var size: CGFloat = 20
  var body: some View {
    ZStack {
      Bolt().fill(LinearGradient(colors: [Color(hex: 0x5EE0A0), Color(hex: 0x1F9D6B)], startPoint: .topLeading, endPoint: .bottomTrailing))
      Bolt().stroke(Color(hex: 0x16805A), style: StrokeStyle(lineWidth: size / 40, lineJoin: .round))
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

/// One colour, for the menu bar, so macOS can tint it for light and dark bars.
func menuBarImage() -> NSImage {
  let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { rect in
    let s = rect.width / 128
    let path = NSBezierPath()
    for (i, q) in Bolt.points.enumerated() {
      let pt = NSPoint(x: q.0 * s, y: q.1 * s)
      i == 0 ? path.move(to: pt) : path.line(to: pt)
    }
    path.close()
    NSColor.black.setFill()
    path.fill()
    return true
  }
  img.isTemplate = true
  img.accessibilityDescription = "Flisk Control"
  return img
}

private struct ButtonBody: View {
  let label: ButtonStyleConfiguration.Label
  let pressed: Bool
  let primary: Bool
  @Environment(\.isEnabled) private var enabled
  var body: some View {
    label
      .font(.system(size: 13, weight: .semibold, design: .rounded))
      .foregroundColor(primary ? .white : Theme.ink)
      .padding(.horizontal, 16).padding(.vertical, 8)
      .background(primary ? Theme.accent.opacity(pressed ? 0.8 : 1) : (pressed ? Theme.hairline : Theme.raised))
      .clipShape(Capsule())
      .opacity(enabled ? 1 : 0.4)
  }
}

struct PrimaryButton: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { ButtonBody(label: configuration.label, pressed: configuration.isPressed, primary: true) }
}
struct SecondaryButton: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View { ButtonBody(label: configuration.label, pressed: configuration.isPressed, primary: false) }
}

/// The text shown in the first run window and in the menu. Kept in one place so they never differ.
enum Words {
  static let leaves = "When you talk in a language this Mac hears by itself (Settings, Talking), the sound stays on this Mac. Otherwise, and while that model is still downloading, it goes to Flisk, where a speech model turns it into text. Flisk does not keep the sound. Silence is not sent, and typing sends no sound. No picture of your screen is taken, unless you start a remote session and tick pictures. When a request needs the AI, Flisk Control sends your words and the names and text of the controls in the front window to the AI in use: Flisk's free AI, unless you pick another. The free Flisk AI can include outside free model providers, so do not use it with private windows open."
  static let short = "This Mac turns what you say into words. In other languages, or while it is still getting ready, Flisk does, and does not keep the sound. When a request needs the AI, your words and the text of the front window go to the AI you pick."
  static let stays = "Fields that macOS marks as password fields are never read. Fields named like a password, code or card are hidden too, and terminals, settings and password managers are read by control names only. In a remote session, which only you can start, the person you allow gets the text of the front window, sealed so that Flisk cannot read it."
  static let dryRun = "Dry run shows what Flisk Control would click and type, but does nothing, so you can check it first."
  static let hotkey = "Control+Option+Space to talk (add Command if it switches language)"
}
