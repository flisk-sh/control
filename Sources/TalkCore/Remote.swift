// A remote session: someone with the code asks, the person at the Mac allows, and every step passes the gate.
// The code, the sealed messages and the rules are here, with no window and no network, so they can be tested.
// website/public/remote.mjs is the other side. The choices are explained in docs/adr.
import CryptoKit
import Foundation

// MARK: the code

/// 160 random bits, shown as FC- and four groups of eight. The room at the relay and the key are both made from it.
public struct RemoteCode: Sendable, Equatable {
  public let secret: Data
  private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

  public init() { secret = SymmetricKey(size: .init(bitCount: 160)).withUnsafeBytes { Data($0) } }
  public init(secret: Data) { precondition(secret.count == 20); self.secret = secret }

  public var text: String {
    var out = "", bits: UInt32 = 0, have = 0
    for b in secret {
      bits = (bits << 8) | UInt32(b); have += 8
      while have >= 5 { have -= 5; out.append(Self.alphabet[Int((bits >> UInt32(have)) & 31)]) }
      bits &= (1 << UInt32(have)) - 1
    }
    let c = Array(out)
    return "FC-" + stride(from: 0, to: 32, by: 8).map { String(c[$0..<$0 + 8]) }.joined(separator: "-")
  }
  public var room: String { derive("room", 16).withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() } }
  public var key: SymmetricKey { derive("key", 32) }

  private func derive(_ info: String, _ count: Int) -> SymmetricKey {
    HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: secret), salt: Data("flisk-control/remote/1".utf8),
                           info: Data(info.utf8), outputByteCount: count)
  }
}

// MARK: the messages

public struct RemoteAsk: Codable, Sendable {
  public var v: Int, n: Int64, client: String, name: String
  public var `do`: String
  public var id: Int?, seen: Int?, text: String?, data: String?
  public init(n: Int64, client: String, name: String = "Claude", do verb: String, id: Int? = nil, seen: Int? = nil, text: String? = nil, data: String? = nil) {
    v = 1; self.n = n; self.client = client; self.name = name; self.do = verb
    self.id = id; self.seen = seen; self.text = text; self.data = data
  }
}
public struct RemoteReply: Codable, Sendable {
  public struct Item: Codable, Sendable { public let id: Int, role: String, label: String, value: String, secure: Bool, focused: Bool }
  public struct View: Codable, Sendable { public let look: Int, app: String, window: String, items: [Item] }
  public var ok: Bool, text: String
  public var screen: View? = nil
  public var data: String? = nil
}

public enum RemoteSeal {
  public static let ask = Data("ask".utf8)
  /// An answer is tied to the exact request it answers, so the relay cannot swap answers.
  public static func answer(to box: Data) -> Data { Data("answer".utf8) + Data(SHA256.hash(data: box)) }
  public static func seal(_ plain: Data, _ key: SymmetricKey, _ aad: Data) throws -> Data {
    guard let box = try AES.GCM.seal(plain, using: key, authenticating: aad).combined else { throw TalkError("Could not seal the message.") }
    return box
  }
  public static func open(_ box: Data, _ key: SymmetricKey, _ aad: Data) throws -> Data {
    try AES.GCM.open(AES.GCM.SealedBox(combined: box), using: key, authenticating: aad)
  }
}

// MARK: the session

public struct RemoteGrant: Sendable, Equatable {
  public let free: Bool          // true: risky steps do not ask, except in settings, terminals and password apps
  public let pictures: Bool
  public let minutes: Int
  public init(free: Bool, pictures: Bool, minutes: Int) { self.free = free; self.pictures = pictures; self.minutes = minutes }
}
public enum RemoteAnswer: Sendable, Equatable { case allow(RemoteGrant), no, silence }

/// What the session needs from the app: the person's answers, and the two things that are not an Action.
public protocol RemoteHost: Sendable {
  func allow(_ name: String) async -> RemoteAnswer
  func confirm(_ question: String) async -> Bool
  func acting(_ action: Action, on screen: Screen)
  func picture() async throws -> Data                             // JPEG of the window that was read last
  func save(_ name: String, _ data: Data) async throws -> String  // the name it was saved under, never over another file
  func log(_ line: String)
  func ended()
}

public actor RemoteDesk {
  private let key: SymmetricKey
  private let reader: ScreenReader, runner: ActionRunner, host: RemoteHost
  private let settle: Duration
  private let dryRun: @Sendable () async -> Bool
  private var client: String?            // the one that was allowed; nobody else gets in with the same code
  private var name = ""
  private var grant: RemoteGrant?
  private var until = Date.distantPast
  private var lastN: Int64 = 0
  private var over = false
  private var screen: Screen?, looks = 0

  public static let maxFile = 4 * 1024 * 1024
  private static let maxSkew: TimeInterval = 120

  public init(code: RemoteCode, reader: ScreenReader, runner: ActionRunner, host: RemoteHost,
              settle: Duration = .milliseconds(700), dryRun: @escaping @Sendable () async -> Bool = { false }) {
    key = code.key; self.reader = reader; self.runner = runner; self.host = host; self.settle = settle; self.dryRun = dryRun
  }

  /// The person pressed Stop, or time is up. A step that is waiting for an answer is dropped when it wakes.
  public func end() { over = true; grant = nil }

  /// One sealed request in, one sealed answer out. Nil for anything not sealed with the code, old or repeated: no hint is given.
  public func handle(_ box: Data) async -> Data? {
    guard !over, let plain = try? RemoteSeal.open(box, key, RemoteSeal.ask), let ask = try? JSONDecoder().decode(RemoteAsk.self, from: plain),
          ask.v == 1, ask.n > lastN, abs(Date().timeIntervalSince1970 - Double(ask.n) / 1000) < Self.maxSkew else { return nil }
    lastN = ask.n
    var reply: RemoteReply
    do { reply = try await answer(ask) } catch {
      reply = RemoteReply(ok: false, text: (error as? TalkError)?.message ?? "That did not work.")
    }
    guard let out = try? JSONEncoder().encode(reply) else { return nil }
    return try? RemoteSeal.seal(out, key, RemoteSeal.answer(to: box))
  }

  private func check() throws {
    guard !over, grant != nil else { throw TalkError("The session has ended.") }
    guard Date() < until else { over = true; host.ended(); throw TalkError("The time for this session is up.") }
  }

  private func answer(_ ask: RemoteAsk) async throws -> RemoteReply {
    if ask.do == "hello" { return try await hello(ask) }
    guard ask.client == client else { throw TalkError("This session is not allowed yet. Connect first.") }
    try check()
    let text = ask.text ?? ""
    switch ask.do {
    case "look": return try await look("Here is the front window.")
    case "stop":
      over = true; host.log("\(name) ended the session"); host.ended()
      return RemoteReply(ok: true, text: "The session has ended.")
    case "click": return try await act(.click(try item(ask)))
    case "type": return try await act(.type(text: text, into: ask.id == nil ? nil : try item(ask)))
    case "press": return try await act(.press(text))
    case "open": return try await act(.open(app: text))
    case "url": return try await act(.openURL(text))
    case "scroll":
      guard let d = Direction(rawValue: text) else { throw TalkError("Scroll up, down, left or right.") }
      return try await act(.scroll(d))
    case "picture": return try await picture()
    case "put": return try await put(text, ask.data ?? "")
    default: throw TalkError("This version of Flisk Control does not know \"\(plainName(ask.do))\".")
    }
  }

  private func hello(_ ask: RemoteAsk) async throws -> RemoteReply {
    guard !ask.client.isEmpty else { throw TalkError("The request has no sender.") }
    if let client {
      // No second Allow window: a leaked code must not be able to nag the person or take the session over.
      guard client == ask.client else { throw TalkError("Someone else already uses this code. Ask for a new one.") }
      try check()
      return try await look("Already allowed.")
    }
    let who = plainName(ask.name)
    let answer = await host.allow(who)
    guard !over else { throw TalkError("The session has ended.") }
    switch answer {
    case .silence: throw TalkError("Nobody pressed Allow. Try again when the person is at the Mac.")
    case .no:
      over = true; host.log("\(who) was refused"); host.ended()
      throw TalkError("The person said no. This code no longer works.")
    case .allow(let g):
      client = ask.client; name = who; grant = g
      until = Date().addingTimeInterval(Double(g.minutes) * 60)
      host.log("\(who) was allowed for \(g.minutes) minutes, \(g.free ? "without questions" : "asking before risky steps")\(g.pictures ? ", with pictures" : "")")
      return try await look("Allowed for \(g.minutes) minutes. \(g.free ? "Most steps do not ask." : "Risky steps ask the person first.")")
    }
  }

  /// Item numbers belong to one list. With another list on the Mac the same number can be another button.
  private func item(_ ask: RemoteAsk) throws -> Int {
    guard let id = ask.id, let now = screen, ask.seen == looks, now.element(id)?.local != true else { throw TalkError("The list has changed. Look again.") }
    return id
  }

  private func act(_ action: Action) async throws -> RemoteReply {
    var now = screen
    if case .click = action {} else if case .type(_, .some) = action {} else {
      now = try? await reader.read()
      screen = nil                                   // that read gave the items new numbers, so the old list is no longer valid
    }
    // Opening an app or a page needs no window; everything else does.
    let blind = Screen(app: "", bundleID: "", window: "", elements: [])
    switch action {
    case .open, .openURL: break
    default: if now == nil { throw TalkError("I cannot see a window. Open an app first, and check that Accessibility is on.") }
    }
    let seen = now ?? blind
    if await dryRun() { throw TalkError("Dry run is on in Flisk Control, so nothing was done.") }
    try check()
    let what = remoteLine(action, seen)
    switch judgeRemote(action, on: seen, free: grant?.free ?? false) {
    case .refuse(let why): host.log("refused: \(what)"); throw TalkError(why)
    case .confirm(let q):
      let yes = await host.confirm("\(name): \(q)")
      try check()                                    // Stop may have been pressed while the question was open
      if !yes { host.log("not allowed: \(what)"); throw TalkError("The person did not allow it: \(q)") }
    case .allow: break
    }
    host.acting(action, on: seen)
    host.log(what)
    try await runner.run(action, on: seen)
    try? await Task.sleep(for: settle)
    return (try? await look("Done: \(what)")) ?? RemoteReply(ok: true, text: "Done: \(what). No window can be read now.")
  }

  private func look(_ text: String) async throws -> RemoteReply {
    let s: Screen
    do { s = try await reader.read() } catch {
      screen = nil
      if text.hasPrefix("Allowed") || text.hasPrefix("Already") { return RemoteReply(ok: true, text: text + " " + ((error as? TalkError)?.message ?? "")) }
      throw error
    }
    try check()
    screen = s; looks += 1
    // The names of other tabs and bookmarks stay on this Mac, as they do for the planning AI.
    return RemoteReply(ok: true, text: text, screen: .init(look: looks, app: s.app, window: s.window, items: s.elements.filter { !$0.local }.map {
      .init(id: $0.id, role: $0.role, label: $0.label, value: $0.secure ? "(hidden)" : $0.value, secure: $0.secure, focused: $0.focused)
    }))
  }

  private func picture() async throws -> RemoteReply {
    guard grant?.pictures == true else { throw TalkError("The person did not allow pictures for this session.") }
    let s = try await reader.read()
    screen = nil                                     // a new read gave the items new numbers
    if remoteCareful(s.bundleID) { throw TalkError("No pictures are taken of \(s.app).") }
    let jpeg = try await host.picture()
    try check()
    host.log("took a picture of \(s.app)")
    return RemoteReply(ok: true, text: "A picture of \(s.app).", data: jpeg.base64EncodedString())
  }

  private func put(_ raw: String, _ base64: String) async throws -> RemoteReply {
    guard let data = Data(base64Encoded: base64), !data.isEmpty else { throw TalkError("The file is empty.") }
    guard data.count <= Self.maxFile else { throw TalkError("That file is too big. The limit is 4 MB.") }
    let file = safeFileName(raw)
    if await dryRun() { throw TalkError("Dry run is on in Flisk Control, so nothing was done.") }
    try check()
    if grant?.free != true {
      let yes = await host.confirm("\(name): Save \"\(file)\" (\(max(1, data.count / 1024)) KB) in Downloads?")
      try check()
      if !yes { host.log("not allowed: save \(file)"); throw TalkError("The person did not allow the file.") }
    }
    let saved = try await host.save(file, data)
    host.log("saved \(saved) in Downloads")
    return RemoteReply(ok: true, text: "Saved as \(saved) in Downloads.")
  }
}

// MARK: plain text for the person

/// The name is chosen by the other side: one short line of ordinary characters.
func plainName(_ s: String) -> String {
  let ok = s.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || " .-_()".unicodeScalars.contains($0) }
  let one = String(String.UnicodeScalarView(ok)).split(separator: " ").joined(separator: " ")
  return one.isEmpty ? "Someone" : String(one.prefix(40))
}

/// A bare file name: no folders, no hidden files, no control or invisible characters that could disguise its ending.
public func safeFileName(_ raw: String) -> String {
  let last = raw.split(whereSeparator: { "/\\:".contains($0) }).last.map(String.init) ?? ""
  let clean = String(String.UnicodeScalarView(last.unicodeScalars.filter {
    ![.control, .format, .lineSeparator, .paragraphSeparator, .privateUse].contains($0.properties.generalCategory)
  })).trimmingCharacters(in: .whitespaces)
  let bare = String(clean.drop { $0 == "." })
  return bare.isEmpty ? "file" : String(bare.suffix(120).drop { $0 == "." })
}

/// One line for the log and the answer. Typed text is counted, never written down.
func remoteLine(_ a: Action, _ s: Screen) -> String {
  func item(_ id: Int) -> String { s.element(id).map { $0.label.isEmpty ? "an unnamed \($0.role)" : "\"\($0.label)\"" } ?? "item \(id)" }
  let app = s.app.isEmpty ? "" : " in \(s.app)"
  switch a {
  case .click(let id): return "click \(item(id))\(app)"
  case .type(let t, let id): return "type \(t.count) characters\(id.map { " into \(item($0))" } ?? "")\(app)"
  case .press(let k): return "press \(k.prefix(40))\(app)"
  case .scroll(let d): return "scroll \(d.rawValue)\(app)"
  case .open(let n): return "open \(n.prefix(60))"
  case .openURL(let u): return "open \(URLComponents(string: u)?.host ?? "a link")"
  case .say, .done: return "nothing"
  }
}
