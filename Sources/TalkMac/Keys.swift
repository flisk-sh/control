// Key names and combos such as "cmd+shift+t", turned into key codes for the current keyboard layout.
import Carbon.HIToolbox
import CoreGraphics
import TalkCore

enum Keys {
  private static let named: [String: CGKeyCode] = [
    "return": 36, "enter": 76, "tab": 48, "space": 49, "delete": 51, "backspace": 51, "escape": 53, "esc": 53,
    "forwarddelete": 117, "left": 123, "right": 124, "down": 125, "up": 126, "home": 115, "end": 119,
    "pageup": 116, "pagedown": 121, "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97,
    "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111]

  struct Combo { let code: CGKeyCode; let flags: CGEventFlags; let isChar: Bool }

  static func parse(_ text: String) throws -> Combo {
    var parts = text.lowercased().split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    if parts.count > 1, parts.last == "" { parts.removeLast(); parts[parts.count - 1] += "+" }   // "cmd++"
    guard let key = parts.last, !key.isEmpty else { throw TalkError("I do not know the key \"\(text)\".") }
    var flags: CGEventFlags = []
    for m in parts.dropLast() {
      switch m {
      case "cmd", "command", "meta": flags.insert(.maskCommand)
      case "ctrl", "control": flags.insert(.maskControl)
      case "alt", "option", "opt": flags.insert(.maskAlternate)
      case "shift": flags.insert(.maskShift)
      default: throw TalkError("I do not know the key \"\(m)\".")
      }
    }
    if let c = named[key] { return Combo(code: c, flags: flags, isChar: false) }
    if key.count == 1, let ch = key.first, let c = code(for: ch) { return Combo(code: c, flags: flags, isChar: true) }
    throw TalkError("I do not know the key \"\(key)\".")
  }

  /// Which physical key makes this character on the current layout. The ASCII-capable layout is used so
  /// shortcuts such as cmd+c still work while a non-Latin layout is active.
  /// The keyboard layout calls only work on the main thread on newer macOS, and steps run off it.
  static func code(for ch: Character) -> CGKeyCode? {
    Thread.isMainThread ? lookUp(ch) : DispatchQueue.main.sync { lookUp(ch) }
  }
  private static func lookUp(_ ch: Character) -> CGKeyCode? {
    guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
          let raw = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
    let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
    guard let bytes = CFDataGetBytePtr(data) else { return nil }
    let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
    let kbd = UInt32(LMGetKbdType())
    for code in 0..<128 {
      var dead: UInt32 = 0, len = 0
      var chars = [UniChar](repeating: 0, count: 4)
      let err = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDown), 0, kbd,
                               OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
      if err == noErr, len == 1, String(utf16CodeUnits: chars, count: 1) == String(ch) { return CGKeyCode(code) }
    }
    return nil
  }
}
