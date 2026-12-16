// The Flisk bolt that shows where the app is about to act. It lets clicks through and never takes focus.
import SwiftUI
import AppKit

enum Mood {
  case listening, thinking, acting, asking
  var color: Color {
    switch self {
    case .listening: return Theme.green
    case .thinking: return Color(hex: 0x4A7DF0)
    case .acting: return Theme.ink
    case .asking: return Color(hex: 0xF0A020)
    }
  }
}

@MainActor final class Companion: ObservableObject {
  @Published fileprivate var mood = Mood.listening
  private let panel: NSPanel
  private static let size: CGFloat = 52

  init() {
    panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: Self.size, height: Self.size),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.level = .statusBar
    panel.hidesOnDeactivate = false
    panel.ignoresMouseEvents = true
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    panel.contentView = NSHostingView(rootView: CompanionView(companion: self))
    panel.setAccessibilityElement(false)      // the panel at the bottom already says all of this in words
  }

  /// Shows the mood. When it was hidden it starts beside the pointer.
  func show(_ m: Mood) {
    mood = m
    if panel.isVisible { return }
    let p = NSEvent.mouseLocation
    panel.setFrameOrigin(NSPoint(x: p.x + 14, y: p.y - Self.size - 6))
    panel.orderFrontRegardless()
  }

  /// Flies to a control. The frame is in Accessibility coordinates, where y grows downwards from the main screen's top.
  func fly(to f: CGRect) {
    guard let top = NSScreen.screens.first?.frame.maxY else { return }
    let x = min(f.maxX - 12, f.minX + 220), y = top - f.midY - Self.size / 2
    let to = NSRect(x: x, y: y, width: Self.size, height: Self.size)
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { panel.setFrame(to, display: true); return }
    NSAnimationContext.runAnimationGroup {
      $0.duration = 0.28
      $0.timingFunction = CAMediaTimingFunction(name: .easeOut)
      panel.animator().setFrame(to, display: true)
    }
  }

  func hide() { panel.orderOut(nil) }
}

private struct CompanionView: View {
  @ObservedObject var companion: Companion
  var body: some View {
    ZStack {
      Circle().fill(Theme.surface)
      Circle().stroke(companion.mood.color, lineWidth: 3)
      BoltMark(size: 28)
    }
    .padding(4)
    .accessibilityHidden(true)
  }
}
