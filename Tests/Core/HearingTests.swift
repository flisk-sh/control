import Foundation
import TalkCore

/// Answers in place of Flisk and keeps how many seconds of sound it was given.
private actor Box {
  private let says: @Sendable (Int) throws -> String
  private(set) var sizes: [Double] = []
  init(_ s: @escaping @Sendable (Int) throws -> String) { says = s }
  func ask(_ d: Data) throws -> String { sizes.append(Double(d.count - 44) / 32_000); return try says(sizes.count) }
}

@MainActor func hearingTests() async {
  func sound(_ s: Double, _ loud: Double) -> [Int16] { (0..<Int(s * 16_000)).map { Int16(sin(Double($0) / 6) * loud) + Int16($0 % 7) } }
  @MainActor func play(_ pieces: [[Int16]], _ says: @escaping @Sendable (Int) throws -> String) async -> (out: [String], sizes: [Double]) {
    let box = Box(says)
    var out: [String] = []
    let h = Hearer(ask: { try await box.ask($0) }, onPartial: { out.append("~" + $0) }, onTurn: { out.append($0) }, onDeaf: { out.append("deaf \($0)") })
    for p in pieces { for i in stride(from: 0, to: p.count, by: 1600) { h.take(Array(p[i..<min(i + 1600, p.count)])); try? await Task.sleep(nanoseconds: 2_000_000) } }
    h.end()
    return (out, await box.sizes)
  }
  let quiet = sound(1.5, 0), talk = sound(0.8, 4000), gap = sound(0.5, 0)
  await test("a pause ends the request, once, and only the speech is sent") {
    let a = await play([quiet, talk, quiet]) { _ in "Scroll down." }
    equal(a.out, ["~Scroll down.", "Scroll down."])
    expect(a.sizes.count == 1 && a.sizes[0] < 1.7, "\(a.sizes)")
  }
  await test("a short pause inside a request does not end it") {
    let a = await play([quiet, talk, gap, talk, quiet]) { $0 == 1 ? "click" : "click sort" }
    equal(a.out, ["~click", "~click sort", "click sort"])
  }
  await test("words show while the person talks") {
    let a = await play([quiet, sound(6, 4000), quiet]) { ["open", "open git", "open github"][min($0, 3) - 1] }
    expect(a.out.first == "~open" && a.out.last == "open github" && a.out.count >= 4, "\(a.out)")
  }
  await test("silence and clicks are never sent") {
    let a = await play([sound(21, 0), quiet]) { _ in "x" }
    equal(a.out, ["deaf quiet"]); expect(a.sizes.isEmpty, "silence was sent")
    let b = await play([quiet, sound(0.07, 9000), quiet]) { _ in "x" }
    expect(b.sizes.isEmpty, "a click was sent")
  }
  await test("noise without words does not end listening") {
    let a = await play([quiet, talk, quiet, talk, quiet]) { $0 == 1 ? "" : "Go back." }
    equal(a.out, ["~Go back.", "Go back."])
  }
  await test("the reason for not hearing is kept") {
    let a = await play([quiet, talk, quiet]) { _ in throw Deaf.limit }
    equal(a.out, ["deaf limit"])
    let b = await play([[Int16](repeating: 0, count: 64_000)]) { _ in "x" }
    expect(b.out.first?.contains("gives no sound") == true, "\(b.out)")
  }
  await test("film credits and lone thanks are not requests") {
    for t in ["Субтитры создавал DimaTorzok", "Thank you for watching!", "Thank you.", "Дякую за перегляд!"] { expect(madeUp(t), t) }
    for t in ["увімкни субтитри", "thank Sam for the gift", "turn on subtitles"] { expect(!madeUp(t), t) }
    // Fillers are not requests, and must not drop a question that is open. A real no is kept.
    for t in ["Okay.", "ok", "Hmm.", "Uh"] { expect(madeUp(t), t) }
    for t in ["no", "stop", "open Okta"] { expect(!madeUp(t), t) }
  }
  await test("simple commands in Ukrainian, sites by name, and docs.new however it is heard") {
    equal(instant("Прокрути вниз.", screen: nil), .scroll(.down)); equal(instant("Відкрий гугл хром", screen: nil), .open(app: "Google Chrome"))
    equal(instant("відкрий ютуб", screen: nil), .openURL("https://www.youtube.com")); equal(instant("відкрий ютуб і знайди Океан Ельзи", screen: nil), nil)
    for t in ["Open Docs New", "Open new tab, docs.new.", "Відкрий нову вкладку DAX.new."] { equal(instant(tidySpeech(t), screen: nil), .openURL("https://docs.new")) }
    equal(tidySpeech("read the docs new version"), "read the docs new version")
  }
  await test("addresses, and spoken answers in more languages") {
    expect(webLink("docs.new") == "https://docs.new" && webLink("flisk.si/docs?a=1") == "https://flisk.si/docs?a=1", "no scheme")
    for t in ["javascript:alert(1)", "me@evil.test", "a:b@evil.test", "https://docs.new", "file:///etc/hosts", "evil.test:80@x.test", "docs"] { equal(webLink(t), t) }
    expect(address("maps.google.com") == "https://maps.google.com" && address("Google Maps") == nil, "address")
    expect(Spoken("Так.") == .yes && Spoken("Yes, please!") == .yes && Spoken("Ні") == .no && Spoken("click save") == .other, "answers")
  }
  await test("a second press hears the whole sentence first") {
    let box = Box { _ in "Write to Maya that Friday works." }
    var out: [String] = []
    let h = Hearer(ask: { try await box.ask($0) }, onPartial: { _ in }, onTurn: { out.append($0) }, onDeaf: { out.append("deaf \($0)") })
    expect(!h.hasSpeech, "nothing said yet")
    for p in [quiet, talk] { for i in stride(from: 0, to: p.count, by: 1600) { h.take(Array(p[i..<min(i + 1600, p.count)])) } }
    expect(h.hasSpeech, "speech heard")
    h.finish(); h.take(talk)
    try? await Task.sleep(nanoseconds: 50_000_000)
    equal(out, ["Write to Maya that Friday works."])
    equal(await box.sizes.count, 1)
  }
  await test("the sound is a plain WAV") {
    let d = wav([1, -2, 3])
    expect(d.count == 50 && d.prefix(4) == Data("RIFF".utf8) && d[40] == 6 && d[46] == 0xFE, "\([UInt8](d))")
  }
}
