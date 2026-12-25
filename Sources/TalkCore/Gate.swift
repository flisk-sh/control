// The safety gate. The model and the text on screen are untrusted, so this is plain code with no model in it.
// It runs for every action, including instant ones.
import Foundation

public func judge(_ action: Action, on screen: Screen, request: String) -> Verdict {
  let app = screen.app.isEmpty ? "this app" : screen.app
  let secureFocused = screen.elements.contains { $0.focused && $0.secure }
  switch action {
  case .say, .done, .scroll:
    return .allow

  case .open(let name):
    // A "name" that is an address is opened as one, so it gets every check an address gets.
    if let u = address(name) { return judge(.openURL(u), on: screen, request: request) }
    // Apps that can run commands or change settings need a yes unless the person named them.
    if isSensitiveApp(name) && !fold(request).contains(fold(name)) { return .confirm("Open \(name)?") }
    return .allow

  case .click(let id):
    guard let el = screen.element(id) else { return .refuse("That item is not on the screen.") }
    let label = one(el.label)
    if label.isEmpty { return .confirm("Click an unnamed \(el.role) in \(app)?") }
    if clickNeedsAsk(label) || unexpected(el, label, request) { return .confirm("Click \"\(short(label, 40))\" in \(app)?") }
    // "flisk.si" is not "flisk.si, Unread messages": a name that only looks like what was said is asked about.
    if let said = otherName(label, than: request) { return .confirm("Click \"\(short(label, 40))\" in \(app)? You said \"\(short(said, 40))\".") }
    return .allow

  case .type(let text, let into):
    if let id = into {
      guard let el = screen.element(id) else { return .refuse("That field is not on the screen.") }
      if el.secure { return .refuse(passwordNo) }
    } else if secureFocused {
      return .refuse(passwordNo)
    } else if !screen.elements.contains(where: { $0.focused && $0.role == "field" }) {
      // With no text field selected the letters are keyboard shortcuts: in a mail app they archive and delete.
      return .confirm("Type \"\(short(text, 40))\" in \(app)? No text field is selected.")
    }
    if text.count > 2000 { return .refuse("That text is too long to type. The limit is 2,000 characters.") }
    let flat = text.replacingOccurrences(of: "\r\n", with: " / ").replacingOccurrences(of: "\n", with: " / ")
      .replacingOccurrences(of: "\r", with: " / ")
    let shown = "\"" + short(flat, 40) + "\""
    if careful(screen.bundleID) { return .confirm("Type \(shown) in \(app)?") }
    if text.contains(where: \.isNewline) { return .confirm("Type \(shown) in \(app)? It includes a new line.") }
    return .allow

  case .press(let raw):
    let c = parseCombo(raw)
    if secureFocused && c.key != "escape" && c.key != "tab" { return .refuse("I will not press keys in a password field.") }
    let ask = Verdict.confirm("Press \(raw) in \(app)?")
    if careful(screen.bundleID) { return ask }
    let plain = c.mods.subtracting(["shift"]).isEmpty            // shift+return still sends in most apps
    if c.mods == ["cmd"] && c.key == "w" { return saidOne(request, closeWords) ? .allow : .confirm("Close this window in \(app)?") }
    // Anything with cmd or ctrl can be an app's own send or delete shortcut: only a short list of safe ones goes through.
    if !c.mods.isDisjoint(with: ["cmd", "ctrl"]) {
      let tabs = c.mods.subtracting(["shift"]) == ["ctrl"] && c.key == "tab"
      let safe = c.mods.subtracting(["shift"]) == ["cmd"] && safeCmdKeys.contains(c.key)
      // Paste hands the clipboard to the app, so it has to be asked for.
      if safe && c.key == "v" && !saidOne(request, pasteWords) { return ask }
      return tabs || safe ? .allow : ask
    }
    // Delete and single letters are an app's own shortcuts outside a text field: mail is archived or deleted that way.
    let typing = screen.elements.first { $0.focused }?.role == "field"
    let erases = ["delete", "backspace", "forwarddelete"].contains(c.key)
    if !typing && (erases || c.key.count == 1) && !namedKey(c.key, request) && !(erases && saidOne(request, deleteWords)) { return ask }
    if c.key == "return" && !plain { return ask }
    if plain && (c.key == "return" || c.key == "space") {
      let focused = screen.elements.first { $0.focused }
      if let f = focused, f.role == "field" {
        if c.key == "return" && !searchField(f) {
          let name = one(f.label)
          let typed = f.value.isEmpty || f.secure ? "" : " It says \"\(short(f.value, 40))\"."
          return .confirm("Press Return in the \(name.isEmpty ? "text" : "\"" + short(name, 40) + "\"") field in \(app)?" + typed)
        }
      } else if let f = focused {
        // Return and space press the focused button, so it is judged like a click on it.
        if clickNeedsAsk(one(f.label)) || unexpected(f, one(f.label), request) { return .confirm("Press \(c.key == "space" ? "Space" : "Return") in \(app)? It may click \"\(short(one(f.label), 40))\".") }
      } else if c.key == "return" {
        // Return can hit a dialog's default button, which may be a risky one.
        if let b = screen.elements.first(where: { $0.role == "button" && clickNeedsAsk(one($0.label)) && !one($0.label).isEmpty }) {
          return .confirm("Press Return in \(app)? It may click \"\(short(one(b.label), 40))\".")
        }
      }
    }
    return .allow

  case .openURL(let s):
    guard let host = webHost(s) else {
      return .refuse("I can only open web links that start with http or https and have no sign-in details.")
    }
    if knownAddress(s) {
      let extra = Set(tokens(URLComponents(string: s).map { $0.path + " " + ($0.query ?? "") } ?? s).filter { $0.count > 2 }).subtracting(tokens(request) + ["search", "maps", "dir", "place", "results", "query", "wiki", "index", "php"])
      let shown = Set(screen.elements.flatMap { tokens($0.label + " " + $0.value) })
      if extra.isDisjoint(with: shown) { return .allow }
      return .confirm("Open \(host) in your browser? The link carries words from the screen.")
    }
    if !said(host, in: request) { return .confirm("Open \(host) in your browser?") }
    // Words from the screen can ride along in the query, so a query or fragment the person did not say is asked about.
    if let c = URLComponents(string: s), c.query != nil || c.fragment != nil, !fold(request).contains(fold(s.components(separatedBy: "://").last ?? s)) {
      return .confirm("Open \(host) in your browser? The link carries extra details.")
    }
    return .allow
  }
}

private let pasteWords: Set<String> = Set(tokens("paste встав вставь вставить вставити plak coller pegar einfügen incolla wklej colar"))
private let closeWords: Set<String> = Set(tokens("close закрий закрой закрити закрыть"))
private let deleteWords: Set<String> = Set(tokens("delete remove erase clear backspace видали видалити удали удалить сотри зітри"))
/// "press k", "hit delete": the person named this very key.
private func namedKey(_ key: String, _ request: String) -> Bool {
  request.range(of: #"\b(press|hit|натисни|нажми)\s+(the\s+|key\s+|letter\s+)*"# + NSRegularExpression.escapedPattern(for: key) + #"(?![\p{L}\p{N}])"#,
                options: [.regularExpression, .caseInsensitive]) != nil
}
private func saidOne(_ request: String, _ words: Set<String>) -> Bool { tokens(request).contains(where: words.contains) }

private let passwordNo = "I will not type into a password field."

/// Searches, routes and front pages of well-known sites. Opening one changes nothing, and nobody but that site sees the address,
/// so words from the screen cannot reach whoever wrote them there. Words that are on the screen and were not said are still asked about. Exact host, path and fields only: these sites also have
/// addresses that send the visitor on to any other site (google.com/url, google.com/amp).
private func knownAddress(_ s: String) -> Bool {
  guard let c = URLComponents(string: s), c.scheme?.lowercased() == "https", c.fragment == nil, c.port == nil, var host = c.host?.lowercased() else { return false }
  if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
  let path = c.path.lowercased(), fields = Set((c.queryItems ?? []).map { $0.name.lowercased() })
  func only(_ allowed: Set<String>) -> Bool { c.query == nil || (!fields.isEmpty && fields.isSubset(of: allowed)) }
  let sites: Set<String> = ["google.com", "maps.google.com", "mail.google.com", "docs.google.com", "drive.google.com", "calendar.google.com", "youtube.com", "github.com", "wikipedia.org",
                            "linkedin.com", "reddit.com", "facebook.com", "instagram.com", "chatgpt.com", "claude.ai", "netflix.com", "flisk.si", "search.flisk.si"]
  if path.isEmpty || path == "/", c.query == nil { return sites.contains(host) || host.hasSuffix(".wikipedia.org") }
  if path.contains("..") || path.contains("//") || c.percentEncodedPath.lowercased().contains("%2f") { return false }
  switch host {
  case "google.com": return path == "/search" ? only(["q", "hl"]) : path.hasPrefix("/maps/dir/") || path.hasPrefix("/maps/search/") || path.hasPrefix("/maps/place/") ? c.query == nil : path == "/maps" && c.query == nil
  case "youtube.com": return path == "/results" && only(["search_query"])
  default: return host.hasSuffix(".wikipedia.org") && (path.hasPrefix("/wiki/") && c.query == nil || path == "/w/index.php" && only(["search"]))
  }
}

// MARK: text helpers

private func one(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
private func short(_ s: String, _ n: Int) -> String { let t = one(s); return t.count > n ? String(t.prefix(n - 3)) + "..." : t }
private func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
private func tokens(_ s: String) -> [String] { fold(s).split { !($0.isLetter || $0.isNumber) }.map(String.init) }

// MARK: risky labels

// Whole words only: "Resend" is not "send". The list is a deny list, so anything it does not know is a gap:
// labels in other scripts (Chinese, Arabic, ...) are therefore always asked about, see clickNeedsAsk.
private let riskyWords: Set<String> = Set(tokens("""
  send submit post publish delete remove erase buy pay order transfer uninstall install allow grant accept agree share invite purchase logout
  confirm approve authorize authorise yes ok okay continue proceed reply checkout withdraw discard trash shutdown restart reboot reset tweet retweet subscribe
  enviar publicar eliminar borrar quitar comprar pagar pedir ordenar transferir desinstalar instalar permitir conceder aceptar compartir invitar confirmar continuar si
  senden absenden abschicken veröffentlichen posten löschen entfernen kaufen bezahlen bestellen überweisen abmelden deinstallieren installieren erlauben zulassen akzeptieren zustimmen teilen einladen bestätigen weiter ja
  envoyer envoyez soumettre publier supprimer supprimez effacer retirer acheter payer commander virer installer désinstaller autoriser accorder accepter accepte partager inviter déconnexion confirmer continuer oui
  verzenden versturen verstuur plaatsen publiceren verwijderen verwijder wissen kopen betalen bestellen overboeken overmaken uitloggen afmelden installeren deinstalleren toestaan accepteren akkoord delen uitnodigen bevestigen doorgaan ja
  надіслати відправити відправ опублікувати видалити видали стерти купити оплатити сплатити замовити переказати встановити дозволити надати прийняти погодитися поділитися запросити вийти підтвердити продовжити так
  отправить отправь отправить опубликовать удалить удали стереть купить оплатить заказать перевести установить разрешить принять согласен поделиться пригласить выйти подтвердить продолжить да
  invia inviare pubblica pubblicare elimina eliminare rimuovi rimuovere acquista acquistare paga pagare ordina trasferisci installa disinstalla consenti accetta condividi invita esci conferma continua
  wyślij wysłać opublikuj usuń kup zapłać zamów przelej zainstaluj zezwól zaakceptuj udostępnij zaproś wyloguj potwierdź kontynuuj tak
  enviar publicar excluir apagar remover comprar pagar pedir transferir instalar permitir aceitar compartilhar convidar sair confirmar continuar sim
  """))
private let riskyPhrases: [[String]] = ["sign out", "log out", "shut down", "empty trash", "move to trash", "cerrar sesión", "estoy de acuerdo", "se déconnecter"].map(tokens)

// Look-alike letters from other alphabets that could hide a risky word ("Ѕend" with a Cyrillic S).
private let lookalikes: [Character: Character] = [
  "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "х": "x", "у": "y", "і": "i", "ѕ": "s", "ј": "j", "к": "k", "ԁ": "d",
  "һ": "h", "ԛ": "q", "ԝ": "w", "ο": "o", "α": "a", "ν": "v", "ρ": "p", "ι": "i", "κ": "k", "τ": "t", "υ": "u", "ε": "e",
]

/// The label as the gate reads it: no invisible characters, one compatibility form, camel case split into words.
private func normalizedLabel(_ s: String) -> String {
  var out = ""
  var prevLower = false
  for u in s.precomposedStringWithCompatibilityMapping.unicodeScalars where u.properties.generalCategory != .format {
    let ch = Character(u)
    if prevLower && ch.isUppercase { out.append(" ") }
    prevLower = ch.isLowercase
    out.append(ch)
  }
  return out
}

private func risky(_ label: String) -> Bool {
  // "si" is yes in Spanish and also the end of an address such as flisk.si. Only that ending is dropped, the rest is still read.
  var have = tokens(normalizedLabel(label).replacingOccurrences(of: #"(?<=[\p{L}\p{N}])\.si(?![\p{L}\p{N}])"#, with: "", options: [.regularExpression, .caseInsensitive]))
  have += have.compactMap { t in
    t.contains(where: { $0.isASCII && $0.isLetter }) && !t.allSatisfy(\.isASCII) ? String(t.map { lookalikes[$0] ?? $0 }) : nil
  }
  if have.contains(where: riskyWords.contains) { return true }
  return riskyPhrases.contains { p in
    have.count >= p.count && (0...(have.count - p.count)).contains { Array(have[$0..<($0 + p.count)]) == p }
  }
}

/// Letters in alphabets the word list does not cover (Chinese, Japanese, Korean, Arabic, Hebrew, Thai, ...).
private func unknownScript(_ s: String) -> Bool {
  s.unicodeScalars.contains { u in
    guard u.properties.isAlphabetic else { return false }
    switch u.value {
    case 0x41...0x24F, 0x1E00...0x1EFF, 0x370...0x3FF, 0x400...0x52F: return false
    default: return true
    }
  }
}

/// A click is asked about when the label is risky, in an alphabet we cannot read, or was cut short (the end may hide a word).
private func clickNeedsAsk(_ label: String) -> Bool {
  risky(label) || unknownScript(label) || (label.count >= 60 && label.hasSuffix("\u{2026}"))
}

/// A button or menu item the person did not name and that is not plainly harmless. The word list above can miss a word,
/// and a web page picks its own button names, so for these two kinds not knowing means asking.
private func unexpected(_ el: Element, _ label: String, _ request: String) -> Bool {
  guard el.role == "button" || el.role == "menu" else { return false }
  let known = harmless.union(tokens(request))
  let words = tokens(normalizedLabel(label))
  // A button that is only a symbol or an emoji says nothing we can check: "🗑" and "➤" are delete and send.
  if words.isEmpty { return !harmlessSymbols.contains(label) }
  return !words.allSatisfy(known.contains)
}

private let harmless: Set<String> = Set(tokens("""
  cancel close back forward next previous open save edit file view window help new tab search find filter sort more less menu options show hide
  play pause mute unmute copy undo redo bold italic refresh reload home details expand collapse zoom in out full screen page top bottom up down left right
  the a an of to this all
  """))

private let sensitiveApps: Set<String> = Set(["Terminal", "iTerm", "iTerm2", "System Settings", "System Preferences", "Keychain Access",
                                               "Passwords", "Script Editor", "Automator", "Shortcuts", "Activity Monitor"].map(fold))

/// The runner drops ".app" and also takes the start of a name, so "Term" and "terminal.app" count as Terminal here.
private func isSensitiveApp(_ name: String) -> Bool {
  let n = fold(name).replacingOccurrences(of: ".app", with: "").trimmingCharacters(in: .whitespaces)
  return !n.isEmpty && sensitiveApps.contains { $0.hasPrefix(n) }
}

private let harmlessSymbols: Set<String> = ["×", "✕", "✖", "+", "−", "-", "‹", "›", "<", ">", "«", "»", "←", "→", "↑", "↓", "…", "⋯", "⋮", "☰", "▶", "⏸", "?"]
private let safeCmdKeys: Set<String> = ["a", "c", "v", "x", "z", "f", "t", "l", "r", "[", "]", "=", "-", "+", "0"]

private let searchWords: Set<String> = Set(tokens("search find buscar suchen rechercher recherche zoeken пошук поиск cerca szukaj pesquisar"))
/// Return in a search box only looks something up. The field says so, never the request.
private func searchField(_ f: Element) -> Bool { tokens(f.label).contains(where: searchWords.contains) }

// MARK: apps where typing is always asked about

private let carefulIDs: Set<String> = [
  "com.apple.terminal", "com.googlecode.iterm2", "dev.warp.warp-stable", "net.kovidgoyal.kitty", "com.mitchellh.ghostty",
  "org.alacritty", "co.zeit.hyper", "com.github.wez.wezterm",
  "com.microsoft.vscode", "com.microsoft.vscodeinsiders", "com.visualstudio.code.oss", "com.vscodium",
  "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf", "dev.zed.zed", "dev.zed.zed-preview",
  "com.apple.systempreferences", "com.apple.keychainaccess", "com.apple.passwords",
  "org.keepassxc.keepassxc", "com.bitwarden.desktop",
]
private let carefulPrefixes = ["com.jetbrains.", "com.1password", "com.agilebits.", "com.lastpass", "com.dashlane", "com.bitwarden."]

/// Terminals, editors, settings and password managers: typing is always asked about, and the reader skips their values.
public func isCarefulApp(_ bundleID: String) -> Bool { careful(bundleID) }

private func careful(_ bundleID: String) -> Bool {
  let b = bundleID.lowercased()
  return carefulIDs.contains(b) || carefulPrefixes.contains { b.hasPrefix($0) }
}

// MARK: remote sessions

/// The same gate for a step that comes from a remote session (docs/adr/0006). `free` is the person's choice in the Allow window
/// to skip the questions. What the gate refuses stays refused, and apps that can run commands or change settings always ask.
public func judgeRemote(_ action: Action, on screen: Screen, free: Bool) -> Verdict {
  var request = ""
  if case .click(let id) = action {
    // The other side picked this very item, which is what naming it means here. Risky names still ask.
    request = screen.element(id)?.label ?? ""
  }
  let verdict = judge(action, on: screen, request: request)
  if case .refuse = verdict { return verdict }
  var always = false
  switch action {
  case .open(let name): always = isSensitiveApp(name)
  case .click, .type, .press: always = remoteCareful(screen.bundleID)
  default: break
  }
  if always {
    if case .confirm = verdict { return verdict }
    if case .click(let id) = action { return .confirm("Click \"\(short(screen.element(id)?.label ?? "", 40))\" in \(screen.app)?") }
    return .confirm("Go on in \(screen.app)?")
  }
  return free ? .allow : verdict
}

private let scriptApps: Set<String> = ["com.apple.scripteditor2", "com.apple.automator", "com.apple.shortcuts", "com.apple.activitymonitor"]
func remoteCareful(_ bundleID: String) -> Bool { careful(bundleID) || scriptApps.contains(bundleID.lowercased()) }

// MARK: key combos

private func parseCombo(_ raw: String) -> (mods: Set<String>, key: String) {
  let alias = ["command": "cmd", "meta": "cmd", "control": "ctrl", "option": "alt", "opt": "alt", "enter": "return",
               "esc": "escape", "backspace": "delete"]
  var parts = raw.lowercased().split(separator: "+", omittingEmptySubsequences: true)
    .map { $0.trimmingCharacters(in: .whitespaces) }
  if raw.hasSuffix("++") { parts.append("+") }
  parts = parts.map { alias[$0] ?? $0 }
  return (Set(parts.dropLast()), parts.last ?? "")
}

// MARK: web links

private func webHost(_ s: String) -> String? {
  guard !s.contains("\\"), !s.contains(where: { $0.isWhitespace || $0.unicodeScalars.contains { $0.value < 32 } }),
        let c = URLComponents(string: s), let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https",
        c.user == nil, c.password == nil, let host = c.host?.lowercased(), !host.isEmpty else { return nil }
  // Foundation and browsers read odd links differently, so also refuse any "@" before the path.
  if let r = s.range(of: "://") {
    let authority = s[r.upperBound...].prefix { !"/?#".contains($0) }
    if authority.contains("@") { return nil }
  }
  return host
}

/// True when the person said this host (or the same host with www) as a whole domain name.
private func said(_ host: String, in request: String) -> Bool {
  func bare(_ h: String) -> String { h.hasPrefix("www.") ? String(h.dropFirst(4)) : h }
  // A domain inside an e-mail address was not a link the person asked for.
  let text = request.lowercased().replacingOccurrences(of: #"[a-z0-9._%+-]+@[a-z0-9.-]+"#, with: " ", options: .regularExpression)
    .replacingOccurrences(of: " dot ", with: ".")
  var spoken: [String] = []
  var rest = text[...]
  while let r = rest.range(of: #"[a-z0-9-]+(\.[a-z0-9-]+)+"#, options: .regularExpression) {
    spoken.append(bare(String(rest[r])))
    rest = rest[r.upperBound...]
  }
  return spoken.contains(bare(host))
}
