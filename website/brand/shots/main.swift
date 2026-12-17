import SwiftUI
import AppKit

let out = CommandLine.arguments[1]

struct Letter: Identifiable { let id = UUID(); let from: String, subject: String, line: String, when: String, tint: UInt32; var unread = false }
let letters = [
  Letter(from: "Maya Ortiz", subject: "Friday", line: "Are we still on for Friday at 3?", when: "09:41", tint: 0x2F8F6B),
  Letter(from: "Tomaž Kranjc", subject: "Offer for the print run", line: "Attached is the new price for 400 copies.", when: "09:12", tint: 0x5B7FB8, unread: true),
  Letter(from: "Ines Duarte", subject: "Photos from the studio", line: "The last six are my favourites.", when: "Yesterday", tint: 0xB8785B),
  Letter(from: "Oskar Lind", subject: "Train tickets", line: "Seats 41 and 42, quiet coach.", when: "Yesterday", tint: 0x8A6FB0),
  Letter(from: "Priya Raman", subject: "Re: Shelf for the hall", line: "It fits with two centimetres to spare.", when: "Tuesday", tint: 0x4E8C96),
]

struct Avatar: View {
  let l: Letter; var size: CGFloat = 34
  var body: some View {
    Circle().fill(Color(hex: l.tint).opacity(0.16)).frame(width: size, height: size)
      .overlay(Text(l.from.split(separator: " ").compactMap(\.first).map(String.init).joined()).font(.system(size: size * 0.37, weight: .semibold)).foregroundColor(Color(hex: l.tint)))
  }
}

struct Lights: View {
  var body: some View {
    HStack(spacing: 8) { ForEach([0xFF5F57, 0xFEBC2E, 0x28C840] as [UInt32], id: \.self) { c in
      Circle().fill(Color(hex: c)).frame(width: 12, height: 12).overlay(Circle().stroke(.black.opacity(0.12), lineWidth: 0.5)) } }
  }
}

struct Tool: View {
  let icon: String; var label: String? = nil
  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: icon).font(.system(size: 14, weight: .regular))
      if let label { Text(label).font(.system(size: 12.5, weight: .medium)) }
    }
    .foregroundColor(Color(white: 0.28)).padding(.horizontal, label == nil ? 0 : 12).frame(width: label == nil ? 32 : nil, height: 30)
    .background(Capsule().fill(Color.white)).overlay(Capsule().stroke(Color.black.opacity(0.09), lineWidth: 1))
  }
}

enum Stage { case read, empty, typed, sent }

struct MailWindow: View {
  let stage: Stage; let compact: Bool
  let me = letters[0]
  var body: some View {
    HStack(spacing: 0) {
      if !compact { list.frame(width: 290).background(Color(hex: 0xF3F5F3)); Rectangle().fill(Color.black.opacity(0.08)).frame(width: 1) }
      reader.frame(maxWidth: .infinity).background(Color.white)
    }
    .frame(width: compact ? 390 : 980, height: compact ? 590 : 600)
    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.black.opacity(0.14), lineWidth: 0.75))
    .environment(\.colorScheme, .light)
  }
  var list: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack { Lights(); Spacer() }.padding(.horizontal, 18).frame(height: 52)
      HStack(alignment: .firstTextBaseline) { Text("Inbox").font(.system(size: 20, weight: .bold)); Spacer(); Text("5").font(.system(size: 12)).foregroundColor(.gray) }
        .foregroundColor(Color(white: 0.12)).padding(.horizontal, 20).padding(.bottom, 10)
      ForEach(Array(letters.enumerated()), id: \.offset) { i, l in
        HStack(alignment: .top, spacing: 10) {
          Avatar(l: l)
          VStack(alignment: .leading, spacing: 2) {
            HStack { Text(l.from).font(.system(size: 13, weight: .semibold)); Spacer(); Text(l.when).font(.system(size: 11)).foregroundColor(Color(white: 0.45)) }
            Text(l.subject).font(.system(size: 12)).foregroundColor(Color(white: 0.22)).lineLimit(1)
            Text(l.line).font(.system(size: 12)).foregroundColor(Color(white: 0.45)).lineLimit(1)
          }
        }
        .foregroundColor(Color(white: 0.12))
        .padding(10).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(i == 0 ? Color(hex: 0xDCEBE3) : .clear))
        .padding(.horizontal, 10).padding(.bottom, 3)
      }
      Spacer(minLength: 0)
    }
  }
  var reader: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        if compact { Lights().padding(.trailing, 6) }
        Tool(icon: "arrowshape.turn.up.left", label: "Reply"); Tool(icon: "archivebox", label: compact ? nil : "Archive")
        Spacer()
        if !compact { Tool(icon: "trash"); Tool(icon: "magnifyingglass") }
      }.padding(.horizontal, compact ? 16 : 20).frame(height: 52)
      Rectangle().fill(Color.black.opacity(0.06)).frame(height: 1)
      VStack(alignment: .leading, spacing: 18) {
        HStack(spacing: 12) {
          Avatar(l: me, size: 42)
          VStack(alignment: .leading, spacing: 2) {
            Text(me.from).font(.system(size: 15, weight: .semibold)); Text("to me").font(.system(size: 12)).foregroundColor(Color(white: 0.45)) }
          Spacer(); Text("Today, 09:41").font(.system(size: 12)).foregroundColor(Color(white: 0.45))
        }
        Text("Friday").font(.system(size: compact ? 22 : 26, weight: .bold))
        Text("Hi,\n\nAre we still on for Friday at 3? I can book the small room if that is easier.\n\nMaya").font(.system(size: 14.5)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
      }.foregroundColor(Color(white: 0.12)).padding(.horizontal, compact ? 20 : 32).padding(.top, 24)
      Spacer(minLength: 12)
      if stage != .read { draft.padding(.horizontal, compact ? 14 : 24).padding(.bottom, compact ? 104 : 92) }
    }
  }
  @ViewBuilder var draft: some View {
    if stage == .sent {
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: "arrowshape.turn.up.left.fill").font(.system(size: 12)).foregroundColor(Color(hex: 0x1FA870)).padding(.top, 2)
        VStack(alignment: .leading, spacing: 3) {
          Text("You replied").font(.system(size: 12)).foregroundColor(Color(white: 0.45))
          Text("Friday at 3 works for me.").font(.system(size: 14.5)).foregroundColor(Color(white: 0.12)) }
        Spacer()
      }.padding(16).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(hex: 0xF1F6F3)))
    } else {
      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 6) { Text("To:").foregroundColor(Color(white: 0.45)); Text("Maya Ortiz").foregroundColor(Color(white: 0.12)) }.font(.system(size: 12.5))
        Text(stage == .typed ? "Friday at 3 works for me." : " ").font(.system(size: 14.5)).foregroundColor(Color(white: 0.12))
        HStack { Spacer(); Text("Send").font(.system(size: 13, weight: .semibold)).foregroundColor(.white).padding(.horizontal, 18).frame(height: 30).background(Capsule().fill(Color(hex: 0x2B6FE0))) }
      }.padding(16).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white))
       .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.black.opacity(0.13), lineWidth: 1))
       .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }
  }
}

struct AiCard: View {
  let names = ["Flisk free AI", "Claude, signed in on this Mac", "Claude, with an API key", "On this Mac, with Ollama"]
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("AI").font(Theme.heading(13)).foregroundColor(Theme.ink)
      ForEach(0..<4, id: \.self) { i in
        HStack(spacing: 8) {
          Image(systemName: i == 0 ? "largecircle.fill.circle" : "circle").foregroundColor(i == 0 ? Theme.accentInk : Theme.muted)
          Text(names[i]).font(Theme.body(13)).foregroundColor(Theme.ink); Spacer()
        }
      }
    }.padding(20).frame(width: 330).background(Theme.bg).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
     .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.hairline)).environment(\.colorScheme, .light)
  }
}

@MainActor func save<V: View>(_ v: V, _ name: String, scale: CGFloat = 2) {
  let r = ImageRenderer(content: v); r.scale = scale; r.isOpaque = false
  guard let cg = r.cgImage else { print("failed", name); return }
  let rep = NSBitmapImageRep(cgImage: cg)
  try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
  print(name, cg.width, cg.height)
}

@MainActor func hud(_ name: String, _ steps: [HudState]) {
  let h = Hud(); for s in steps { h.show(s) }
  save(HudView(hud: h), name, scale: 3)
}

MainActor.assumeIsolated {
  _ = NSApplication.shared
  for (c, t) in [(false, ""), (true, "-small")] {
    save(MailWindow(stage: .read, compact: c), "mail-read" + t); save(MailWindow(stage: .empty, compact: c), "mail-empty" + t)
    save(MailWindow(stage: .typed, compact: c), "mail-typed" + t); save(MailWindow(stage: .sent, compact: c), "mail-sent" + t)
  }
  let say = "Tell Maya that Friday works, and send it"
  hud("hud-listen0", [.listening("")])
  hud("hud-listen1", [.listening("Tell Maya that Friday")])
  hud("hud-listen2", [.listening(say)])
  hud("hud-think", [.listening(say), .thinking])
  hud("hud-reply", [.listening(say), .doing("Clicking Reply in Mail")])
  hud("hud-type", [.listening(say), .doing("Clicking Reply in Mail"), .doing("Typing \"Friday at 3 works for me.\" into Message in Mail")])
  hud("hud-ask", [.listening(say), .doing("Clicking Reply in Mail"), .doing("Typing \"Friday at 3 works for me.\" into Message in Mail"), .confirm("Click \"Send\" in Mail?")])
  hud("hud-dry", [.listening(say), .doing("Would click Reply in Mail (dry run)"), .doing("Would type \"Friday at 3 works for me.\" into Message in Mail (dry run)"), .doing("Would click Send in Mail (dry run)")])
  save(AiCard(), "ai", scale: 3)
  hud("hud-done", [.listening(say), .answer("Sent.")])
  hud("hud-no", [.listening(say), .answer("Okay. I did not do that.")])
  for (n, m) in [("listening", Mood.listening), ("thinking", .thinking), ("acting", .acting), ("asking", .asking)] {
    let c = Companion(); c.mood = m; save(CompanionView(companion: c).frame(width: 52, height: 52), "bolt-" + n, scale: 3)
  }
}
