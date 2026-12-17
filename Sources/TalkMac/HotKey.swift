// Press Control+Option+Space once to talk. Press Esc twice quickly to stop.
// Carbon hot keys work without needing Input Monitoring.
// Esc twice uses a key monitor, which sees nothing while a password field has the keyboard (Secure Event Input).
// So Control+Option+Esc is a second stop that always works, and the menu has a Stop item too.
import AppKit
import Carbon.HIToolbox

@MainActor
public final class HotKey {
  private let onPress: () -> Void, onStop: () -> Void
  private var ref: EventHotKeyRef?
  private var stopRef: EventHotKeyRef?
  private var otherRef: EventHotKeyRef?
  private var handler: EventHandlerRef?
  private var monitors: [Any] = []
  private var lastEsc = Date.distantPast

  public init(onPress: @escaping () -> Void, onStop: @escaping () -> Void) {
    self.onPress = onPress; self.onStop = onStop
  }

  /// False when the key is already taken by another app.
  public func start() -> Bool {
    stop()
    var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))]
    let me = Unmanaged.passUnretained(self).toOpaque()
    guard InstallEventHandler(GetApplicationEventTarget(), hotKeyCallback, 1, &types, me, &handler) == noErr else { return false }
    let id = EventHotKeyID(signature: OSType(0x464C5441), id: 1)   // "FLTA"
    guard RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref) == noErr else {
      stop(); return false
    }
    // Macs with two keyboard languages often switch between them with Control+Option+Space, so Command may be added.
    RegisterEventHotKey(UInt32(kVK_Space), UInt32(controlKey | optionKey | cmdKey), EventHotKeyID(signature: OSType(0x464C5441), id: 3),
                        GetApplicationEventTarget(), 0, &otherRef)
    // Best effort: if another app owns this key, Esc twice and the menu still stop.
    RegisterEventHotKey(UInt32(kVK_Escape), UInt32(controlKey | optionKey), EventHotKeyID(signature: OSType(0x464C5441), id: 2),
                        GetApplicationEventTarget(), 0, &stopRef)
    let esc: (NSEvent) -> Void = { [weak self] e in
      guard e.keyCode == UInt16(kVK_Escape) else { return }
      MainActor.assumeIsolated { self?.escape() }
    }
    if let g = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: esc) { monitors.append(g) }
    if let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { e in esc(e); return e }) { monitors.append(l) }
    return true
  }

  public func stop() {
    if let r = ref { UnregisterEventHotKey(r); ref = nil }
    if let r = stopRef { UnregisterEventHotKey(r); stopRef = nil }
    if let r = otherRef { UnregisterEventHotKey(r); otherRef = nil }
    if let h = handler { RemoveEventHandler(h); handler = nil }
    for m in monitors { NSEvent.removeMonitor(m) }
    monitors = []
  }

  fileprivate func fired(id: UInt32) {
    if id == 2 { onStop() } else { onPress() }
  }

  private func escape() {
    let now = Date()
    if now.timeIntervalSince(lastEsc) <= 0.6 { lastEsc = .distantPast; onStop() } else { lastEsc = now }
  }
}

private func hotKeyCallback(_: EventHandlerCallRef?, _ event: EventRef?, _ data: UnsafeMutableRawPointer?) -> OSStatus {
  guard let event, let data else { return OSStatus(eventNotHandledErr) }
  var hk = EventHotKeyID()
  GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &hk)
  let key = Unmanaged<HotKey>.fromOpaque(data).takeUnretainedValue()
  MainActor.assumeIsolated { key.fired(id: hk.id) }
  return noErr
}
