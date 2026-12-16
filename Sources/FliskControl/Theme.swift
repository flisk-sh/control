// The Flisk "Corporate" look: charcoal, hairlines, 4 px corners, white primary buttons.
import SwiftUI
import AppKit

extension Color {
  init(hex: UInt32) {
    self.init(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255, opacity: 1)
  }
}

enum Theme {
  static let bg = Color(hex: 0x090A0B)
  static let surface = Color(hex: 0x111113)
  static let raised = Color(hex: 0x151619)
  static let ink = Color(hex: 0xECEDEE)
  static let muted = Color.white.opacity(0.55)
  static let hairline = Color.white.opacity(0.09)
  static let accent = Color(hex: 0x4E7BBC)
  static let accentInk = Color(hex: 0x97B2D8)
  static let green = Color(hex: 0x22C55E)
  static let corner: CGFloat = 4

  private static let mono: String? = ["JetBrainsMono-Bold", "JetBrainsMono-Regular"].first { NSFont(name: $0, size: 12) != nil }
  /// Headings use JetBrains Mono when it is installed, else the system monospaced font.
  static func heading(_ size: CGFloat) -> Font {
    if let mono { return .custom(mono, size: size) }
    return .system(size: size, weight: .semibold, design: .monospaced)
  }
  static func body(_ size: CGFloat = 13) -> Font { .system(size: size) }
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
      .font(.system(size: 13, weight: .medium))
      .foregroundColor(primary ? Theme.bg : Theme.ink)
      .padding(.horizontal, 12).padding(.vertical, 6)
      .background(primary ? Color.white.opacity(pressed ? 0.8 : 1) : (pressed ? Theme.surface : Theme.raised))
      .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
      .overlay(RoundedRectangle(cornerRadius: Theme.corner).stroke(primary ? Color.clear : Theme.hairline))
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
  static let leaves = "Your voice and your screen picture never leave this Mac. When a request needs the AI, Flisk Control sends your words and the names and text of the controls in the front window to the AI you picked. With the free Flisk AI that can include outside free model providers, so do not use it with private windows open."
  static let stays = "Fields that macOS marks as password fields are never read. Fields named like a password, code or card are hidden too, and terminals, settings and password managers are read by control names only."
  static let dryRun = "Dry run shows what Flisk Control would click and type, but does nothing, so you can check it first."
  static let hotkey = "Hold Control+Option+Space to talk, tap it to type"
}
