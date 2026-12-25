// What a browser shows around the page: other tabs, bookmarks, history. Their names say what a person reads and which accounts
// they use, so they never go to the AI. Pure text rules; TalkMac says what is in the page and what is around it.
import Foundation

private let browserIDs = ["com.apple.safari", "com.google.chrome", "org.chromium.chromium", "org.mozilla.", "com.brave.browser",
                          "com.microsoft.edgemac", "com.vivaldi.vivaldi", "com.operasoftware.", "company.thebrowser.",
                          "com.duckduckgo.macos.browser", "com.kagi.kagimacos", "app.zen-browser.", "si.flisk.browser"]

public func isBrowser(_ bundleID: String) -> Bool {
  let b = bundleID.lowercased()
  return browserIDs.contains { b.hasPrefix($0) }
}

/// Browsers in which a test proves that no other tab's name leaves the Mac. In all others the AI gets only the page (docs/adr/0013).
public func isTestedBrowser(_ bundleID: String) -> Bool { ["com.apple.safari", "com.google.chrome"].contains(bundleID.lowercased()) }

/// Tabs that are windows joined together, as in Finder: the one in front has the window's name. The others say what else is
/// open, so they stay on this Mac. Tabs that are parts of one window, such as "General" in settings, are told.
public func areWindowTabs(_ tabs: [String], window: String) -> Bool { !window.isEmpty && tabs.count > 1 && tabs.contains(window) }

/// Chrome adds a tab's memory to its name. That number changes all the time, so the same tab would look like another one.
public func tabName(_ label: String) -> String {
  label.replacingOccurrences(of: #" - Memory usage - [0-9.,]+ [KMGT]?B$"#, with: "", options: .regularExpression)
}

private let ownWords: Set<String> = Set("""
  back forward reload refresh stop home new tab tabs window search address and bar close minimize zoom full screen enter exit
  bookmark bookmarks this page show hide side sidebar panel menu more options downloads history extensions profile settings
  reader view translate open in split the a of to
  """.split(whereSeparator: \.isWhitespace).map(String.init))

/// True for something around the page that must stay on this Mac. Not knowing means keeping it: some browsers draw tabs as
/// plain buttons, so only the address field and buttons named with the browser's own words are told to the AI.
public func staysLocal(role: String, label: String) -> Bool {
  if role == "field" { return false }
  guard role == "button" || role == "menu" || role == "checkbox" else { return true }
  let words = label.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
  return !words.allSatisfy(ownWords.contains)
}

/// Address, host and path of a web page, or nil for anything that is not http or https (a browser's own panels are web views too).
public func pageAddress(_ url: String) -> String? {
  guard let c = URLComponents(string: url), let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
        let host = c.host?.lowercased(), !host.isEmpty else { return nil }
  return "\(scheme)://\(host)\(c.port.map { ":\($0)" } ?? "")\(c.path.isEmpty ? "/" : c.path)"
}

func pageHost(_ page: String) -> String { URLComponents(string: page)?.host?.lowercased() ?? "" }

/// The page in front is this site or a part of it: "cloudflare.com" also means dash.cloudflare.com.
func isOn(_ site: String, _ page: String) -> Bool {
  let want = site.lowercased(), host = pageHost(page)
  return !want.isEmpty && (host == want || host.hasSuffix("." + want))
}
