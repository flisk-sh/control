import CryptoKit
import Foundation
import TalkCore

private final class Desk: ScreenReader, ActionRunner, RemoteHost, @unchecked Sendable {
  var screen: Screen, answer: RemoteAnswer, yes = true
  var ran: [Action] = [], questions: [String] = [], lines: [String] = [], saved: [String] = [], allows = 0, endings = 0
  var whileAsking: () async -> Void = {}
  init(_ screen: Screen, _ answer: RemoteAnswer) { self.screen = screen; self.answer = answer }
  func read() async throws -> Screen { screen }
  func run(_ action: Action, on screen: Screen) async throws { ran.append(action) }
  func allow(_ name: String) async -> RemoteAnswer { allows += 1; return answer }
  func confirm(_ q: String) async -> Bool { questions.append(q); await whileAsking(); return yes }
  func acting(_ action: Action, on screen: Screen) {}
  func picture() async throws -> Data { Data([1, 2, 3]) }
  func save(_ name: String, _ data: Data) async throws -> String { saved.append(name); return name }
  func log(_ line: String) { lines.append(line) }
  func ended() { endings += 1 }
}

private let page = Screen(app: "Chrome", bundleID: "com.google.chrome", window: "Plugins", elements: [
  Element(id: 1, role: "button", label: "Upload plugin"), Element(id: 2, role: "button", label: "Delete"),
  Element(id: 3, role: "field", label: "Name", focused: true), Element(id: 4, role: "field", label: "Password", value: "x", secure: true)])

private final class Caller: @unchecked Sendable {
  let code = RemoteCode(), desk: RemoteDesk, mac: Desk, id: String
  private var n = Int64(Date().timeIntervalSince1970 * 1000)
  init(_ mac: Desk, id: String = "c1") {
    self.mac = mac; self.id = id
    desk = RemoteDesk(code: code, reader: mac, runner: mac, host: mac, settle: .zero)
  }
  func box(_ verb: String, id item: Int? = nil, seen: Int? = nil, text: String? = nil, data: String? = nil, client: String? = nil, at: Int64? = nil) throws -> Data {
    n += 1
    let ask = RemoteAsk(n: at ?? n, client: client ?? id, do: verb, id: item, seen: seen, text: text, data: data)
    return try RemoteSeal.seal(JSONEncoder().encode(ask), code.key, RemoteSeal.ask)
  }
  func send(_ b: Data) async throws -> RemoteReply? {
    guard let r = await desk.handle(b) else { return nil }
    return try JSONDecoder().decode(RemoteReply.self, from: RemoteSeal.open(r, code.key, RemoteSeal.answer(to: b)))
  }
  func call(_ verb: String, id item: Int? = nil, seen: Int? = nil, text: String? = nil, data: String? = nil, client: String? = nil) async throws -> RemoteReply? {
    try await send(box(verb, id: item, seen: seen, text: text, data: data, client: client))
  }
}
private let asks = RemoteAnswer.allow(RemoteGrant(free: false, pictures: false, minutes: 30))
private let free = RemoteAnswer.allow(RemoteGrant(free: true, pictures: true, minutes: 30))

func remoteTests() async {
  // Made with website/public/remote.mjs. If one of these fails, the Mac and the command no longer understand each other.
  await test("remote: the code, the room, the key and the seal match remote.mjs") {
    let c = RemoteCode(secret: Data(0..<20))
    equal(c.text, "FC-000G40R4-0M30E209-185GR38E-1W8124GK")
    equal(c.room, "3a7d22e810bbbab7f5de20724610910b")
    equal(c.key.withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }, "2a2c9ef0ed0db7fe660a9de8f4e13d77a2f277ba6acd511ffe204eba8b0eb95d")
    let ask = Data(base64Encoded: "BwcHBwcHBwcHBwcHza7iX0CX5DDML1yL9Zrldls/Jwm+MRHBFihp0Xy0An/J22MKmsETkWcIw4DF8mExLBBHMPZjuG2vYMLAzkcgGgLGr3cdkksC+oPYo2YeLlnrxH4=")!
    let got = try JSONDecoder().decode(RemoteAsk.self, from: RemoteSeal.open(ask, c.key, RemoteSeal.ask))
    equal(got.do, "look"); equal(got.name, "Claude")
    let answer = Data(base64Encoded: "CQkJCQkJCQkJCQkJVXkoCCssNmgGIi1BmwyFnedwbcHm0O8GfzwH")!
    equal(try RemoteSeal.open(answer, c.key, RemoteSeal.answer(to: ask)), Data(#"{"ok":true}"#.utf8))
  }
  await test("remote: two codes are never the same") { let a = RemoteCode(), b = RemoteCode(); expect(a != b) }

  await test("remote: nothing works before Allow") {
    let c = Caller(Desk(page, asks))
    let r = try await c.call("click", id: 1, seen: 1)
    equal(r?.ok, false); expect(c.mac.ran.isEmpty); expect(r?.screen == nil)
  }
  await test("remote: allowed, a named button is clicked and a new list comes back") {
    let c = Caller(Desk(page, asks))
    let hello = try await c.call("hello")
    equal(hello?.screen?.items.count, 4); equal(hello?.screen?.items[3].value, "(hidden)")
    let r = try await c.call("click", id: 1, seen: hello?.screen?.look)
    equal(r?.ok, true); equal(c.mac.ran, [.click(1)]); equal(c.mac.questions, []); equal(r?.screen?.look, 2)
  }
  await test("remote: a risky button asks, and no means no") {
    let c = Caller(Desk(page, asks)); c.mac.yes = false
    _ = try await c.call("hello")
    let r = try await c.call("click", id: 2, seen: 1)
    equal(r?.ok, false); equal(c.mac.questions.count, 1); expect(c.mac.ran.isEmpty)
  }
  await test("remote: Stop while a question is open wins over Yes") {
    let c = Caller(Desk(page, asks))
    _ = try await c.call("hello")
    c.mac.whileAsking = { await c.desk.end() }
    equal(try await c.call("click", id: 2, seen: 1)?.ok, false); expect(c.mac.ran.isEmpty)
    expect(try await c.call("look") == nil, "an ended session stays silent")
  }
  await test("remote: without questions, risky steps run but password fields and settings stay guarded") {
    let c = Caller(Desk(page, free))
    _ = try await c.call("hello")
    equal(try await c.call("click", id: 2, seen: 1)?.ok, true); equal(c.mac.questions, [])
    equal(try await c.call("type", id: 4, seen: 2, text: "secret")?.ok, false)
    c.mac.yes = false
    for app in ["Terminal", "terminal.app", "Term", "System Settings"] { equal(try await c.call("open", text: app)?.ok, false) }
    equal(c.mac.questions.count, 4)
    c.mac.screen = Screen(app: "System Settings", bundleID: "com.apple.systempreferences", window: "", elements: [Element(id: 1, role: "tab", label: "General")])
    let l = try await c.call("look")
    equal(try await c.call("click", id: 1, seen: l?.screen?.look)?.ok, false)
    equal(try await c.call("picture")?.ok, false)
    equal(c.mac.ran, [.click(2)])
  }
  await test("remote: a number from an older list is refused") {
    let c = Caller(Desk(page, free))
    _ = try await c.call("hello"); _ = try await c.call("look")
    equal(try await c.call("click", id: 1, seen: 1)?.ok, false); expect(c.mac.ran.isEmpty)
  }
  await test("remote: other tabs are not told and cannot be clicked") {
    let tab = Element(id: 5, role: "tab", label: "My bank", local: true)
    let c = Caller(Desk(Screen(app: page.app, bundleID: page.bundleID, window: page.window, elements: page.elements + [tab]), free))
    let h = try await c.call("hello")
    equal(h?.screen?.items.map(\.id), [1, 2, 3, 4])
    equal(try await c.call("click", id: 5, seen: 1)?.ok, false); expect(c.mac.ran.isEmpty)
  }
  await test("remote: a repeated, old or wrongly sealed request gets no answer") {
    let c = Caller(Desk(page, free))
    _ = try await c.call("hello")
    let b = try c.box("press", text: "return")
    equal(try await c.send(b)?.ok, true); expect(try await c.send(b) == nil)
    expect(try await c.send(c.box("look", at: Int64(Date().timeIntervalSince1970 * 1000) - 600_000)) == nil)
    let other = try RemoteSeal.seal(Data("{}".utf8), RemoteCode().key, RemoteSeal.ask)
    expect(await c.desk.handle(other) == nil); expect(await c.desk.handle(Data([1])) == nil)
    equal(c.mac.ran.count, 1)
  }
  await test("remote: a second client with the same code gets nothing and shows no window") {
    let c = Caller(Desk(page, free))
    _ = try await c.call("hello")
    equal(try await c.call("hello", client: "thief")?.ok, false); equal(try await c.call("look", client: "thief")?.ok, false)
    equal(c.mac.allows, 1)
  }
  await test("remote: No ends the code, silence does not") {
    let c = Caller(Desk(page, .silence))
    equal(try await c.call("hello")?.ok, false); equal(c.mac.endings, 0)
    c.mac.answer = .no
    equal(try await c.call("hello")?.ok, false); equal(c.mac.endings, 1)
    expect(try await c.call("hello") == nil)
  }
  await test("remote: time runs out") {
    let c = Caller(Desk(page, .allow(RemoteGrant(free: true, pictures: true, minutes: 0))))
    _ = try await c.call("hello")
    expect(try await c.call("press", text: "return")?.ok != true); expect(c.mac.ran.isEmpty); equal(c.mac.endings, 1)
  }
  await test("remote: pictures need their own tick") {
    let c = Caller(Desk(page, asks)); _ = try await c.call("hello")
    equal(try await c.call("picture")?.ok, false)
    let d = Caller(Desk(page, free)); _ = try await d.call("hello")
    equal(try await d.call("picture")?.data, "AQID")
  }
  await test("remote: a file asks, and keeps only a plain name") {
    let c = Caller(Desk(page, asks)); _ = try await c.call("hello")
    equal(try await c.call("put", text: "../../.zshrc", data: "AQID")?.ok, true)
    equal(c.mac.saved, ["zshrc"]); equal(c.mac.questions.count, 1)
    equal(safeFileName("a\u{202E}gpj.app"), "agpj.app"); equal(safeFileName("/"), "file")
  }
  await test("remote: typed text is not in the log") {
    let c = Caller(Desk(page, free)); _ = try await c.call("hello")
    _ = try await c.call("type", id: 3, seen: 1, text: "my words")
    expect(!c.mac.lines.joined().contains("my words")); expect(c.mac.lines.joined().contains("8 characters"))
  }
}
