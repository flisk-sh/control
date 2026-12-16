// A tiny window for tests. It writes one line per real event to the --log file,
// so a test can prove what happened instead of trusting the Accessibility answer.
//   TalkFixture --log events.txt [--seconds 60] [--background]
import AppKit

let args = CommandLine.arguments
func option(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
let logPath = option("--log")
let seconds = Double(option("--seconds") ?? "") ?? 60
let background = args.contains("--background")

func log(_ line: String) {
  guard let logPath, let data = (line + "\n").data(using: .utf8) else { return }
  if let h = FileHandle(forWritingAtPath: logPath) { h.seekToEndOfFile(); h.write(data); try? h.close() }
  else { FileManager.default.createFile(atPath: logPath, contents: data) }
}

final class Fixture: NSObject, NSApplicationDelegate, NSTextFieldDelegate {
  let window = NSWindow(contentRect: NSRect(x: 200, y: 300, width: 420, height: 300), styleMask: [.titled, .closable], backing: .buffered, defer: false)
  let name = NSTextField(string: ""), password = NSSecureTextField(string: "hunter2-do-not-leak")
  let remember = NSButton(checkboxWithTitle: "Remember me", target: nil, action: nil)
  let status = NSTextField(labelWithString: "Ready")

  func applicationDidFinishLaunching(_ n: Notification) {
    window.title = "Flisk Control Fixture"
    window.isReleasedWhenClosed = false
    let content = window.contentView!
    func place(_ v: NSView, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat = 24) { v.frame = NSRect(x: x, y: y, width: w, height: h); content.addSubview(v) }
    let nameLabel = NSTextField(labelWithString: "Name"), passLabel = NSTextField(labelWithString: "Password")
    place(nameLabel, 20, 250, 80); place(name, 110, 250, 280)
    place(passLabel, 20, 210, 80); place(password, 110, 210, 280)
    name.setAccessibilityLabel("Name"); password.setAccessibilityLabel("Password")
    name.delegate = self; password.delegate = self
    place(remember, 110, 170, 200)
    remember.target = self; remember.action = #selector(toggled)
    var x: CGFloat = 20
    for (title, sel) in [("Save", #selector(save)), ("Send", #selector(send)), ("Clear", #selector(clear))] {
      let b = NSButton(title: title, target: self, action: sel)
      place(b, x, 120, 90); x += 100
    }
    place(status, 20, 70, 380)
    status.setAccessibilityLabel("Status")
    window.initialFirstResponder = name
    if background { window.orderFrontRegardless() } else { NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil) }
    print("pid \(ProcessInfo.processInfo.processIdentifier)")
    fflush(stdout)
    Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { _ in NSApp.terminate(nil) }
  }

  // Never writes the password text, only that it changed.
  func controlTextDidChange(_ n: Notification) {
    log((n.object as? NSTextField) === password ? "password-changed" : "name-typed name=\(name.stringValue)")
  }
  @objc func save() { log("save name=\(name.stringValue)"); status.stringValue = "Saved" }
  @objc func send() { log("send"); status.stringValue = "Sent" }
  @objc func clear() { name.stringValue = ""; log("clear"); status.stringValue = "Cleared" }
  @objc func toggled() { log("remember=\(remember.state == .on ? 1 : 0)") }
  func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let fixture = Fixture()
app.delegate = fixture
app.run()
