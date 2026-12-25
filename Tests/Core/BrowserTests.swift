import Foundation
import TalkCore

private let cloudflare = "https://dash.cloudflare.com/abc/home", claude = "https://claude.ai/code"
private func dia(_ page: String, _ link: String = "flisk.si", more: [Element] = []) -> Screen {
  Screen(app: "Dia", bundleID: "company.thebrowser.dia", window: "Front page", elements: [
    Element(id: 1, role: "tab", label: "Inbox (3) sam@example.com", local: true),
    Element(id: 2, role: "field", label: "Address and search bar"),
    Element(id: 3, role: "link", label: link),
  ] + more, page: page)
}

private final class Rig: ScreenReader, ActionRunner, Brain, @unchecked Sendable {
  var screens: [Screen]; var batches: [[Action]] = []; var answer = true
  private(set) var reads = 0, ran: [Action] = [], saw: [(Screen, [Step])] = [], questions: [String] = [], end = ""
  init(_ s: Screen...) { screens = s }
  func read() async throws -> Screen { reads += 1; return screens[min(reads, screens.count) - 1] }
  func run(_ a: Action, on s: Screen) async throws { ran.append(a) }
  func next(request: String, screen: Screen, history: [Step]) async throws -> [Action] {
    saw.append((screen, history)); return saw.count <= batches.count ? batches[saw.count - 1] : [.done("ok")]
  }
  func go(_ words: String, site: String? = nil, dry: Bool = false) async {
    await TalkLoop(reader: self, runner: self, brain: self, dryRun: dry, confirm: { [self] q in questions.append(q); return answer },
                   onEvent: { [self] e in switch e { case .finished(let t), .failed(let t): end = t; default: break } },
                   settle: .zero, site: site).handle(words)
  }
}

func browserTests() async {
  await test("other tabs never reach the AI, the page does") {
    let t = renderScreen(dia(cloudflare))
    expect(!t.contains("Inbox") && !t.contains("sam@example.com"), t); expect(!t.contains("[1]"), t)
    expect(t.contains("[3] link \"flisk.si\"") && t.contains("Address and search bar") && t.contains("private"), t)
    expect(!t.contains("dash.cloudflare.com"), "the page address stays here too")
  }
  await test("around the page only the browser's own words are told") {
    for l in ["Back", "Reload this page", "New Tab", "Bookmark this tab", "Extensions"] { expect(!staysLocal(role: "button", label: l), l) }
    for l in ["Inbox (3) sam@example.com", "Close Inbox", "My bank", "Проєкт", "Alex (Work)"] { expect(staysLocal(role: "button", label: l), l) }
    for r in ["tab", "row", "link", "text"] { expect(staysLocal(role: r, label: "Home"), r) }
    expect(!staysLocal(role: "field", label: "Address"))
    for b in ["com.google.Chrome", "com.apple.Safari", "company.thebrowser.dia", "org.mozilla.firefox"] { expect(isBrowser(b), b) }
    for b in ["com.apple.mail", "com.apple.finder", ""] { expect(!isBrowser(b), b) }
  }
  await test("only browsers with a test are read around the page, and joined windows keep their names here") {
    expect(isTestedBrowser("com.google.Chrome") && isTestedBrowser("com.apple.Safari"))
    for b in ["company.thebrowser.dia", "com.google.Chrome.canary", "org.mozilla.firefox", ""] { expect(!isTestedBrowser(b), b) }
    expect(areWindowTabs(["Taxes", "Downloads"], window: "Downloads"))
    for w in ["Settings", ""] { expect(!areWindowTabs(["General", "Advanced"], window: w), w) }
    expect(!areWindowTabs(["Downloads"], window: "Downloads"))
    equal(tabName("Quokka - Memory usage - 10.6 MB"), "Quokka"); equal(tabName("Memory usage - a guide"), "Memory usage - a guide")
  }
  await test("a browser whose page is not there yet: the AI is not asked, a simple command still works") {
    let s = Screen(app: "Google Chrome", bundleID: "com.google.Chrome", window: "Page", elements: [], ready: false)
    let r = Rig(s); await r.go("find my invoice")
    equal(r.saw.count, 0); equal(r.ran, []); expect(r.end.contains("not ready yet"), r.end)
    let i = Rig(s); await i.go("press escape"); equal(i.ran, [.press("escape")])
  }
  await test("page addresses leave out the query, and a browser's own panels are no page") {
    equal(pageAddress("https://Dash.Cloudflare.com/x?token=1#y"), "https://dash.cloudflare.com/x"); equal(pageAddress("https://a.test"), "https://a.test/")
    for u in ["chrome://settings", "about:blank", "", "file:///etc"] { equal(pageAddress(u), nil) }
  }
  await test("the person can still click a tab by name, and no message names it") {
    let r = Rig(dia(cloudflare), dia(claude))
    await r.go("click Inbox (3) sam@example.com")
    equal(r.ran, [.click(1)]); equal(r.saw.count, 0); expect(!r.end.contains("Inbox"), r.end)
  }
  await test("a link on the page comes before a tab of the same name") {
    let s = dia(cloudflare, more: [Element(id: 4, role: "tab", label: "flisk.si", local: true)])
    equal(instant("click flisk.si", screen: s), .click(3))
  }
  await test("an id the AI was not given is refused") {
    let r = Rig(dia(cloudflare)); r.batches = [[.scroll(.down), .click(1)]]
    await r.go("find my mail")
    equal(r.ran, [.scroll(.down)]); expect(r.saw[1].1.contains { $0.result.contains("not on the screen") })
  }
  await test("another tab came to the front while the AI thought: the same name there is not clicked") {
    let r = Rig(dia(cloudflare), dia(claude)); r.batches = [[.click(3)]]
    await r.go("show the domain settings")
    equal(r.ran, []); equal(r.saw.count, 2); expect(r.saw[1].1.contains { $0.result.contains("changed") })
  }
  await test("after our own click the next page of the same site is fine, another site is not") {
    let next = dia("https://dash.cloudflare.com/abc/flisk.si")
    let r = Rig(dia(cloudflare), dia(cloudflare), next); r.batches = [[.scroll(.down), .click(3), .click(3), .done("ok")]]
    await r.go("go to the domain"); equal(r.ran, [.scroll(.down), .click(3), .click(3)])
    let o = Rig(dia(cloudflare), dia(cloudflare), dia(claude)); o.batches = [[.click(3), .click(3)]]
    await o.go("go to the domain"); equal(o.ran, [.click(3)])
  }
  await test("a yes is void when another page came to the front meanwhile") {
    let send = [Element(id: 4, role: "button", label: "Send")]
    let r = Rig(dia(cloudflare, more: send), dia(claude, more: send)); await r.go("click send")
    equal(r.questions.count, 1); equal(r.ran, [])
  }
  await test("with a site given, nothing is clicked or told to the AI on another page") {
    for words in ["click flisk.si", "find the settings"] {
      for dry in [false, true] {
        let r = Rig(dia(claude)); r.batches = [[.click(3)]]; await r.go(words, site: "dash.cloudflare.com", dry: dry)
        equal(r.ran, []); equal(r.saw.count, 0); expect(r.end.contains("dash.cloudflare.com is not in front"), r.end)
      }
    }
    let ok = Rig(dia(cloudflare), dia("https://dash.cloudflare.com/abc/flisk.si")); await ok.go("click flisk.si", site: "cloudflare.com")
    equal(ok.ran, [.click(3)]); equal(ok.end, "Clicked \"flisk.si\".")
    let tab = Rig(dia(cloudflare)); await tab.go("click Inbox (3) sam@example.com", site: "cloudflare.com"); equal(tab.ran, [])
    let trick = Rig(dia("https://evilcloudflare.com/")); await trick.go("click flisk.si", site: "cloudflare.com"); equal(trick.ran, [])
  }
  await test("a click that did nothing is not called done") {
    let r = Rig(dia(cloudflare)); await r.go("click flisk.si")
    equal(r.ran, [.click(3)]); equal(r.end, "Pressed \"flisk.si\", but I see no change on the screen.")
    let late = Rig(dia(cloudflare), dia(cloudflare), dia(cloudflare), dia("https://dash.cloudflare.com/x")); await late.go("click flisk.si")
    equal(late.end, "Clicked \"flisk.si\".")
    let ai = Rig(dia(cloudflare)); ai.batches = [[.click(3)]]; await ai.go("show the domain")
    expect(ai.saw[1].1.contains { $0.result.contains("No change seen yet") })
  }
  await test("a name that only looks like what was said is asked about") {
    let r = Rig(dia(claude, "flisk.si, Unread messages")); r.answer = false; await r.go("click flisk.si")
    equal(r.questions, ["Click \"flisk.si, Unread messages\" in Dia? You said \"flisk.si\"."]); equal(r.ran, [])
    let press = Rig(dia(claude, "flisk.si, Unread messages")); press.answer = false; await press.go("press flisk.si"); equal(press.ran, [])
    let ai = Rig(dia(claude, "Domain list")); ai.batches = [[.click(3)]]; ai.answer = false; await ai.go("click flisk.si")
    equal(ai.questions.count, 1); equal(ai.ran, [])
    for words in ["open the domain", "click the first link", "click flisk.si and scroll down"] { equal(judge(.click(3), on: dia(claude, "Domain list"), request: words), .allow) }
  }
  await test("the end of flisk.si is not a Spanish yes, but Si is") {
    func ask(_ l: String) -> Bool { judge(.click(3), on: dia(claude, l), request: "do it") != .allow }
    for l in ["flisk.si", "chat.flisk.si", "Open flisk.si/about"] { expect(!ask(l), l) }
    for l in ["Si", "Sí", "Si, borrar", "delete.si", "Vale. Si", ".si"] { expect(ask(l), l) }
  }
}
