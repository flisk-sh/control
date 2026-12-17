import TalkCore

private let screen = Screen(app: "Mail", bundleID: "com.apple.mail", window: "Inbox", elements: [
  Element(id: 1, role: "button", label: "Send"),
  Element(id: 2, role: "button", label: "Save Draft"),
  Element(id: 3, role: "button", label: "Cancel"),
  Element(id: 4, role: "field", label: "Subject"),
  Element(id: 5, role: "link", label: "Settings"),
  Element(id: 6, role: "button", label: "Settings Help"),
  Element(id: 7, role: "text", label: "Hello there"),
  Element(id: 8, role: "button", label: "Reply"),
  Element(id: 9, role: "button", label: "Reply"),
  Element(id: 10, role: "button", label: "Resend code"),
  Element(id: 11, role: "button", label: "Archive Now"),
])

func instantTests() async {
  await test("fixed phrases") {
    let cases: [(String, Action)] = [
      ("scroll down", .scroll(.down)), ("Scroll up.", .scroll(.up)), ("please scroll down", .scroll(.down)),
      ("can you scroll up please", .scroll(.up)), ("Hey, could you scroll down?", .scroll(.down)),
      ("next tab", .press("ctrl+tab")), ("previous tab", .press("ctrl+shift+tab")),
      ("new tab", .press("cmd+t")), ("open a new tab", .press("cmd+t")), ("close tab", .press("cmd+w")),
      ("go back", .press("cmd+[")), ("go forward", .press("cmd+]")),
      ("zoom in", .press("cmd+=")), ("zoom out", .press("cmd+-")),
      ("undo", .press("cmd+z")), ("redo", .press("cmd+shift+z")), ("copy", .press("cmd+c")),
      ("paste", .press("cmd+v")), ("select all", .press("cmd+a")), ("Select all!", .press("cmd+a")),
      ("ok, undo", .press("cmd+z")), ("okay undo", .press("cmd+z")),
      ("left", .press("left")), ("Влево.", .press("left")), ("вправо", .press("right")), ("move up", .press("up")), ("swipe down", .press("down")),
    ]
    for (heard, want) in cases { equal(instant(heard, screen: nil), want) }
  }
  await test("press a combo") {
    let cases: [(String, Action?)] = [
      ("press cmd+t", .press("cmd+t")), ("press command shift t", .press("cmd+shift+t")),
      ("press control option delete", .press("ctrl+alt+delete")),
      ("press return", .press("return")), ("press enter", .press("return")), ("press escape", .press("escape")),
      ("press left arrow", .press("left")), ("press f5", .press("f5")), ("press command plus k", .press("cmd+k")),
      ("press the send button", nil), ("press", nil), ("press cmd", nil), ("press a b", nil), ("press cmd+f20", nil),
    ]
    for (heard, want) in cases { equal(instant(heard, screen: nil), want, line: #line) }
  }
  await test("open an app, a domain or a link") {
    let cases: [(String, Action?)] = [
      ("open Mail", .open(app: "Mail")), ("Open safari please", .open(app: "safari")),
      ("open System Settings", .open(app: "System Settings")), ("open Visual Studio Code.", .open(app: "Visual Studio Code")),
      ("open flisk.sh", .openURL("https://flisk.sh")), ("open flisk dot sh", .openURL("https://flisk.sh")),
      ("open https://flisk.sh/docs", .openURL("https://flisk.sh/docs")), ("open example.com.", .openURL("https://example.com")),
      ("open Mail and write to Sam", nil), ("open Mail then Safari", nil), ("open the door", nil),
      ("open settings", nil), ("open my notes", nil), ("open Notes.app", nil), ("open readme.md", nil),
      ("open", nil), ("open a file", nil), ("open Mail, Notes", nil), ("open rm -rf /", nil),
      ("open Mail; say hi", nil), ("open tab", nil),
    ]
    for (heard, want) in cases { if instant(heard, screen: nil) != want { expect(false, "\(heard)") } }
  }
  await test("ordinals, pointing words and talk about typing are left to the model") {
    let scr = Screen(app: "Safari", bundleID: "x", window: "", elements: [
      Element(id: 1, role: "link", label: "Second Amendment explained"), Element(id: 2, role: "link", label: "Weather"),
      Element(id: 3, role: "field", label: "First name"), Element(id: 4, role: "button", label: "Remove this item")])
    for h in ["click the second link", "click the first link", "click this", "click next", "click the last one"] {
      equal(instant(h, screen: scr), nil)
    }
    equal(instant("click weather", screen: scr), .click(2))
    for h in ["open first result", "open second one", "open latest email", "open install.css", "open style.css"] { equal(instant(h, screen: nil), nil) }
    for h in ["Type hello. Press enter.", "type hello, press enter", "Type your name in the box", "type in the search box"] {
      equal(instant(h, screen: nil), nil)
    }
    equal(instant("type Hello, World.", screen: nil), .type(text: "Hello, World", into: nil))
  }
  await test("type keeps casing and refuses compounds") {
    equal(instant("type Hello World", screen: nil), .type(text: "Hello World", into: nil))
    equal(instant("Please type Hello, World.", screen: nil), .type(text: "Hello, World", into: nil))
    equal(instant("type what's up?", screen: nil), .type(text: "what's up?", into: nil))
    equal(instant("type \"Sam\"", screen: nil), .type(text: "Sam", into: nil))
    equal(instant("type hello and press return", screen: nil), nil)
    equal(instant("type hello and then click send", screen: nil), nil)
    equal(instant("type", screen: nil), nil)
    equal(instant("typewriter", screen: nil), nil)
  }
  await test("other everyday ways to say the same commands") {
    let cases: [(String, Action)] = [
      ("Open the Notes app.", .open(app: "Notes")), ("відкрий програму Телеграм", .open(app: "Telegram")),
      ("Undo that.", .press("cmd+z")), ("page down", .scroll(.down)), ("scroll up a bit", .scroll(.up)),
      ("прокрути трохи вниз", .scroll(.down)), ("hit escape", .press("escape")), ("скопіюй", .press("cmd+c")),
      ("Open google.com slash maps", .openURL("https://google.com/maps")),
    ]
    for (heard, want) in cases { equal(instant(heard, screen: nil), want) }
    equal(instant("open the app", screen: nil), nil)
    equal(instant("press send", screen: screen), .click(1))
    equal(instant("tap Cancel", screen: screen), .click(3))
    for t in ["stop", "Stop.", "never mind", "Стоп!"] { expect(Spoken.isStop(t), t) }
    for t in ["stop the video", "cancel", "no"] { expect(!Spoken.isStop(t), t) }
  }
  await test("click needs exactly one match") {
    equal(instant("click Send", screen: screen), .click(1))
    equal(instant("click on the send button", screen: screen), .click(1))
    equal(instant("Click save draft.", screen: screen), .click(2))
    equal(instant("click subject", screen: screen), .click(4))
    equal(instant("click settings", screen: screen), .click(5))        // exact beats contains
    equal(instant("click help", screen: screen), .click(6))            // one contains match
    equal(instant("click draft", screen: screen), .click(2))
    equal(instant("click reply", screen: screen), nil)                 // two exact matches
    equal(instant("click cancel", screen: screen), .click(3))
    equal(instant("click send", screen: nil), nil)                     // no screen
    equal(instant("click hello there", screen: screen), nil)           // plain text is not clickable
    equal(instant("click end", screen: screen), nil)                   // whole words only
    equal(instant("click code", screen: screen), .click(10))
    equal(instant("click re", screen: screen), nil)                    // too short
    equal(instant("click the thing that is missing", screen: screen), nil)
    equal(instant("click send and then close the window", screen: screen), nil)
    equal(instant("click", screen: screen), nil)
  }
  await test("unsure things go to the model") {
    for heard in ["", "   ", "write an email to Sam", "scroll down and click send", "what time is it", "go to the shop",
                  "undo that and redo it", "copy the first line", "paste into the subject", "close all tabs"] {
      if instant(heard, screen: screen) != nil { expect(false, heard) }
    }
  }
}
