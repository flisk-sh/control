// Runs one spoken task: instant command if there is one, otherwise ask the model in short rounds.
// Every action goes through the gate. Stop by cancelling the Task that runs handle.
import Foundation

public actor TalkLoop {
  private let reader: ScreenReader
  private let runner: ActionRunner
  private let brain: Brain
  private let dryRun: Bool
  private let confirm: @Sendable (String) async -> Bool
  private let onEvent: @Sendable (TalkEvent) -> Void
  private let settle: Duration
  private let site: String?          // act only while this site is in front, and never read another page to the AI

  public init(reader: ScreenReader, runner: ActionRunner, brain: Brain, dryRun: Bool, site: String? = nil,
              confirm: @escaping @Sendable (String) async -> Bool, onEvent: @escaping @Sendable (TalkEvent) -> Void) {
    self.init(reader: reader, runner: runner, brain: brain, dryRun: dryRun, confirm: confirm, onEvent: onEvent,
              settle: .milliseconds(350), site: site)
  }

  /// Same, with a chosen wait after an action that can change the screen (tests use a tiny one).
  public init(reader: ScreenReader, runner: ActionRunner, brain: Brain, dryRun: Bool,
              confirm: @escaping @Sendable (String) async -> Bool, onEvent: @escaping @Sendable (TalkEvent) -> Void,
              settle: Duration, site: String? = nil) {
    self.site = site
    self.reader = reader; self.runner = runner; self.brain = brain; self.dryRun = dryRun
    self.confirm = confirm; self.onEvent = onEvent; self.settle = settle
  }

  public func handle(_ heard: String) async {
    let request = heard.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !request.isEmpty else { return }
    switch await execute(request) {
    case .finished(let t): onEvent(.finished(t))
    case .failed(let t): onEvent(.failed(t))
    case .stopped: onEvent(.stopped)   // the only place that emits it, so it happens once
    }
  }

  // MARK: one task

  private enum Ending { case finished(String), failed(String), stopped }
  private enum Batch { case end(Ending), more(Screen?), completed }
  private struct RunState {
    var cur: Screen                 // the latest read; the runner's ids refer to this one
    var history: [Step] = []
    var brainCalls = 0
    var actionCount = 0
    var last: Action?
    var streak = 0
    var checkedDone = false         // asked once more after something was opened and the model said done
    var clickedOn: Screen?          // what was there before the last click, until the next look
    var dirty = false               // the screen may have changed since `cur` was read
  }

  private static let maxBrainCalls = 6
  private static let maxActions = 20
  private static let tooMany = "That is taking too many steps, so I stopped."

  private func execute(_ request: String) async -> Ending {
    if Task.isCancelled { return .stopped }
    var screen: Screen
    do { screen = try await reader.read() } catch {
      if Task.isCancelled { return .stopped }
      // Opening an app or an address needs no look at the screen: it works with our own window in front, or none at all.
      let blind = Screen(app: "", bundleID: "", window: "", elements: [])
      switch instant(request, screen: blind) {
      case .open?, .openURL?: screen = blind
      default: return .failed((error as? TalkError)?.message ?? "I cannot see the screen. Check that Accessibility is on.")
      }
    }
    var st = RunState(cur: screen)

    if let a = instant(request, screen: screen) {
      switch await runBatch([a], seen: screen, request: request, st: &st, instant: true) {
      case .end(let e): return e
      case .completed:
        if case .click(let id) = a, !dryRun, let before = st.clickedOn, await nothingChanged(since: before, id) {
          return .finished("Pressed \(shownName(id, before)), but I see no change on the screen.")
        }
        return .finished(summary(a, screen))
      case .more(let s): if let s { screen = s }   // the screen moved on: let the model plan it
      }
    }

    while true {
      if Task.isCancelled { return .stopped }
      guard st.brainCalls < Self.maxBrainCalls else { return .failed(Self.tooMany) }
      if let no = wrongPage(screen) { return .failed(no) }   // before the AI sees it
      if !screen.ready { return .failed("\(screen.app) has just started and its page is not ready yet. Say it again in a moment.") }
      st.brainCalls += 1
      onEvent(.thinking)
      let actions: [Action]
      do { actions = try await brain.next(request: request, screen: screen, history: st.history) }
      catch {
        return Task.isCancelled ? .stopped : .failed((error as? TalkError)?.message ?? "I could not reach the model. Try again in a moment.")
      }
      if Task.isCancelled { return .stopped }
      if actions.isEmpty { return .failed("I did not know what to do.") }
      st.dirty = true   // time passed while the model thought
      var next: Screen?
      switch await runBatch(actions, seen: screen, request: request, st: &st, instant: false) {
      case .end(let e): return e
      case .more(let s): next = s
      case .completed: break
      }
      if let next { screen = next }
      else if let s = await freshRead() { noteClick(&st, s); screen = s; st.cur = s }
      else { return Task.isCancelled ? .stopped : .failed("I lost sight of the screen.") }
    }
  }

  /// Runs the actions in order. `seen` is the screen the ids were chosen from.
  private func runBatch(_ actions: [Action], seen: Screen, request: String, st: inout RunState, instant: Bool) async -> Batch {
    var lastSaid: String?
    var touchedMac = false
    var appMayChange = false      // an open in this batch means later steps may meet another app
    var clicked = false
    var mayNavigate = false       // a click or a key of ours can lead to another page of the same site
    var firstInBatch = true       // only the first step still matches what the model saw
    for var action in actions {
      if Task.isCancelled { return .end(.stopped) }
      switch action {
      case .say(let t):
        onEvent(.said(t)); st.history.append(Step(action: action, result: "ok")); lastSaid = t; continue
      case .done(let t):
        // "Open the map and find a route": a quick model opens the map and says done. Show it the new page once.
        if appMayChange || clicked, !st.checkedDone, st.brainCalls < Self.maxBrainCalls, hasParts(request) {
          let now = appMayChange ? nil : await freshRead()   // a click counts only when it led to another window
          if appMayChange || (now != nil && (now?.bundleID != seen.bundleID || now?.window != seen.window)) {
            st.checkedDone = true
            st.history.append(Step(action: action, result: "The new window is open now. Do what is left of the request. If nothing is left, say done."))
            return .more(nil)
          }
        }
        // The answer the person should see and hear is the said text, not a bare "Answered.".
        st.history.append(Step(action: action, result: "ok")); return .end(.finished(lastSaid ?? t))
      default: break
      }
      touchedMac = true
      defer { firstInBatch = false; if opensApp(action) { appMayChange = true }; if case .click = action { clicked = true; mayNavigate = true }; if case .press = action { mayNavigate = true } }

      if instant, let site, let id = idOf(action), seen.element(id)?.local == true {
        return .end(.failed("That is not on \(site), so I did nothing."))
      }
      // The list the model got leaves these out, so an id for one is a guess.
      if !instant, let id = idOf(action), seen.element(id)?.local == true {
        st.history.append(Step(action: action, result: "That item is not on the screen.")); return .more(nil)
      }
      if dryRun {
        if !opensApp(action), let no = wrongPage(st.cur) { return .end(.failed(no)) }
        if case .refuse(let why) = judge(action, on: st.cur, request: request) { return .end(.failed(why)) }
        onEvent(.acting(action))
        if settle > .zero { do { try await Task.sleep(for: settle * 2) } catch { return .end(.stopped) } }   // slow enough to follow
        continue
      }
      if st.actionCount >= Self.maxActions { return .end(.failed(Self.tooMany)) }
      // Repeating a key or a scroll is normal ("down three times"); repeating a click, typing or opening is a stuck model.
      let streak = action == st.last ? st.streak + 1 : 1
      if streak >= 3, repeatable(action) == false { return .end(.failed("I kept trying the same thing, so I stopped.")) }

      if st.dirty {
        guard let fresh = await freshRead() else { return .end(Task.isCancelled ? .stopped : .failed("I lost sight of the screen.")) }
        st.dirty = false
        noteClick(&st, fresh)
        if !opensApp(action) && !appMayChange {
          // The person may have switched apps while the model thought: never act in an app the model did not see.
          let moved = fresh.bundleID != seen.bundleID || otherPage(seen, fresh, sameSiteIsFine: mayNavigate)
            || (firstInBatch && usesFocus(action) && !sameFocus(seen, fresh))
          if moved {
            st.history.append(Step(action: action, result: "The screen changed, so I did not do this."))
            st.cur = fresh; return .more(fresh)
          }
        }
        // Our own steps add buttons and suggestions, so the numbers shift: find the very same control again.
        if !firstInBatch, let id = idOf(action), !same(seen.element(id), fresh.element(id)), let new = moved(id, from: seen, to: fresh) {
          action = retarget(action, new)
        } else if let id = idOf(action) {
          guard seen.element(id) != nil else {   // the model made up an id: tell it, do not guess
            st.history.append(Step(action: action, result: "That item is not on the screen."))
            st.cur = fresh; return .more(fresh)
          }
          if !same(seen.element(id), fresh.element(id)) {
            st.history.append(Step(action: action, result: "The screen changed, so I did not do this."))
            st.cur = fresh; return .more(fresh)
          }
        }
        st.cur = fresh
      }

      if !opensApp(action), let no = wrongPage(st.cur) { return .end(.failed(no)) }
      switch judge(action, on: st.cur, request: request) {
      case .allow: break
      case .refuse(let why):
        st.history.append(Step(action: action, result: why)); return .end(.failed(why))
      case .confirm(let question):
        onEvent(.asking(action))
        guard let yes = await ask(question) else { return .end(.stopped) }
        if !yes {
          st.history.append(Step(action: action, result: "The person said no."))
          return .end(.finished("Okay. I did not do that."))
        }
        // The screen may have changed while the person thought: look again before acting.
        guard let fresh = await freshRead() else { return .end(Task.isCancelled ? .stopped : .failed("I lost sight of the screen.")) }
        if Task.isCancelled { return .end(.stopped) }
        var unchanged = sameTarget(action, st.cur, fresh)
        let again = judge(action, on: fresh, request: request)
        // A different question on the fresh screen means the person said yes to something else.
        if case .confirm(let q2) = again, q2 != question { unchanged = false }
        st.cur = fresh
        if let no = wrongPage(fresh), !opensApp(action) { return .end(.failed(no)) }
        if !unchanged {
          st.history.append(Step(action: action, result: "The screen changed, so I did not do this."))
          return .more(fresh)
        }
        if case .refuse(let why) = again {
          st.history.append(Step(action: action, result: why)); return .end(.failed(why))
        }
      }

      if Task.isCancelled { return .end(.stopped) }
      onEvent(.acting(action))
      st.last = action; st.streak = streak; st.actionCount += 1
      do {
        try await runner.run(action, on: st.cur)
        st.history.append(Step(action: action, result: "ok"))
        if case .click = action { st.clickedOn = st.cur }
      } catch {
        if Task.isCancelled { return .end(.stopped) }
        let why = (error as? TalkError)?.message ?? "That did not work."
        st.history.append(Step(action: action, result: why))
        // An instant "open x" can be a guess at an app name, so the model gets to try; other instant failures end.
        if instant, case .open = action { return .more(nil) }
        return instant ? .end(.failed(why)) : .more(nil)   // the model sees the failure and can try another way
      }
      if case .type = action { st.dirty = true }   // focus and buttons may have changed: judge the next step on what is there now
      if changesScreen(action) {
        if settle > .zero { do { try await Task.sleep(for: settle) } catch { return .end(.stopped) } }
        st.dirty = true
      }
    }
    if !touchedMac, let said = lastSaid { return .end(.finished(said)) }
    if dryRun { return .end(.finished("Dry run: I did not touch anything.")) }
    return .completed
  }

  // MARK: helpers

  private func freshRead() async -> Screen? { try? await reader.read() }

  private func wrongPage(_ s: Screen) -> String? {
    guard let site, !isOn(site, s.page) else { return nil }
    return "\(site) is not in front, so I did nothing."
  }

  /// Tells the model when its last click did nothing, so it does not go on as if it had worked.
  private func noteClick(_ st: inout RunState, _ now: Screen) {
    guard let before = st.clickedOn else { return }
    st.clickedOn = nil
    if let last = st.history.last, case .click(let id) = last.action, last.result == "ok", unchanged(before, now, id) {
      st.history[st.history.count - 1] = Step(action: last.action, result: "Pressed once. No change seen yet, it may be slow. Do not press it again unless the screen shows it failed.")
    }
  }

  /// Looks a few times, because a page can take a second to answer. A look that fails proves nothing.
  private func nothingChanged(since before: Screen, _ id: Int) async -> Bool {
    for n in 0..<4 {
      if n > 0, settle > .zero { try? await Task.sleep(for: settle) }
      guard !Task.isCancelled, let now = await freshRead(), unchanged(before, now, id) else { return false }
    }
    return true
  }

  /// Asks the person. Returns nil when the task is cancelled while the question is open.
  private func ask(_ question: String) async -> Bool? {
    let answer = Answer()
    let confirm = self.confirm
    return await withTaskCancellationHandler {
      await withCheckedContinuation { (c: CheckedContinuation<Bool?, Never>) in
        answer.install(c)
        answer.attach(Task { answer.finish(await confirm(question)) })
      }
    } onCancel: { answer.finish(nil) }
  }
}

// MARK: pure helpers

/// Resumes the waiting task once, from whichever comes first: the answer or the cancel.
private final class Answer: @unchecked Sendable {
  private let lock = NSLock()
  private var cont: CheckedContinuation<Bool?, Never>?
  private var task: Task<Void, Never>?
  private var done = false
  private var value: Bool?

  func install(_ c: CheckedContinuation<Bool?, Never>) {
    lock.lock()
    if done { let v = value; lock.unlock(); c.resume(returning: v) } else { cont = c; lock.unlock() }
  }
  func attach(_ t: Task<Void, Never>) {
    lock.lock(); let stop = done && value == nil; if !done { task = t }; lock.unlock()
    if stop { t.cancel() }
  }
  func finish(_ v: Bool?) {
    lock.lock()
    if done { lock.unlock(); return }
    done = true; value = v
    let c = cont, t = task; cont = nil; task = nil
    lock.unlock()
    if v == nil { t?.cancel() }   // let the question go away too
    c?.resume(returning: v)
  }
}

private func idOf(_ a: Action) -> Int? {
  switch a {
  case .click(let id): return id
  case .type(_, let into): return into
  default: return nil
  }
}

/// The new number of a control, when it was the only one with its role and name before and still is.
private func moved(_ id: Int, from old: Screen, to new: Screen) -> Int? {
  guard let was = old.element(id), !was.label.isEmpty, old.elements.filter({ same($0, was) }).count == 1 else { return nil }
  let now = new.elements.filter { same($0, was) }
  return now.count == 1 ? now[0].id : nil
}
private func retarget(_ a: Action, _ id: Int) -> Action {
  switch a {
  case .click: return .click(id)
  case .type(let t, _): return .type(text: t, into: id)
  default: return a
  }
}

private func same(_ a: Element?, _ b: Element?) -> Bool {
  guard let a, let b else { return false }
  return a.role == b.role && a.label == b.label
}

/// Another page is in front than the one the ids came from. After our own click only another site counts.
private func otherPage(_ a: Screen, _ b: Screen, sameSiteIsFine: Bool) -> Bool {
  sameSiteIsFine ? pageHost(a.page) != pageHost(b.page) : a.page != b.page
}

/// Nothing a person could see is different. Focus alone is no answer to a click, unless it was a click into a field.
private func unchanged(_ a: Screen, _ b: Screen, _ clicked: Int) -> Bool {
  func seen(_ s: Screen) -> [[String]] { s.elements.map { [$0.role, $0.label, $0.value] } }
  if a.bundleID != b.bundleID || a.window != b.window || a.page != b.page || seen(a) != seen(b) { return false }
  return !(a.element(clicked)?.role == "field" && b.element(clicked)?.focused == true)
}

/// The name for a message. What stays on this Mac is not named: the message can go to the AI with the next request.
private func shownName(_ id: Int, _ s: Screen) -> String {
  guard let e = s.element(id), !e.local else { return "it" }
  return "\"\(e.label)\""
}

/// Still safe to do what was just confirmed: same app, same window, same controls, same target and focus.
private func sameTarget(_ action: Action, _ old: Screen, _ new: Screen) -> Bool {
  switch action {
  case .click, .type, .press:
    guard old.bundleID == new.bundleID, old.window == new.window, old.page == new.page else { return false }
    // Compare the controls by role and name only: values and captions change on their own.
    func shape(_ s: Screen) -> [String] { s.elements.filter { $0.role != "text" }.map { $0.role + "|" + $0.label } }
    guard shape(old) == shape(new) else { return false }
    if let id = idOf(action) { return same(old.element(id), new.element(id)) }
    let a = old.elements.first { $0.focused }, b = new.elements.first { $0.focused }
    return (a == nil && b == nil) || same(a, b)
  default:
    return true
  }
}

/// Goes to whatever has the focus, so it must still be the same thing. A scroll does not.
private func usesFocus(_ a: Action) -> Bool {
  switch a {
  case .press, .type(_, nil): return true
  default: return false
  }
}

/// Nothing focused before and after is no change either.
private func sameFocus(_ a: Screen, _ b: Screen) -> Bool {
  let x = a.elements.first { $0.focused }, y = b.elements.first { $0.focused }
  return (x == nil && y == nil) || same(x, y)
}

/// More than one thing was asked, as far as the words show. A wrong yes only costs one more look.
private func hasParts(_ request: String) -> Bool {
  request.range(of: #",|\b(and|then|after|і|й|та|потім|щоб|и|потом|затем|en|dan|und|dann|et|puis|y|luego|e|poi)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
}

private func opensApp(_ a: Action) -> Bool {
  switch a {
  case .open, .openURL: return true
  default: return false
  }
}

/// Keys and scrolls may repeat; the other actions repeated three times mean the model is stuck.
private func repeatable(_ a: Action) -> Bool {
  switch a {
  case .press, .scroll: return true
  default: return false
  }
}

private func changesScreen(_ a: Action) -> Bool {
  switch a {
  case .click, .press, .open, .openURL: return true
  default: return false
  }
}

private func summary(_ a: Action, _ screen: Screen) -> String {
  switch a {
  case .click(let id): return "Clicked \(shownName(id, screen))."
  case .type: return "Typed it."
  case .press(let k): return "Pressed \(k)."
  case .scroll(let d): return "Scrolled \(d.rawValue)."
  case .open(let app): return "Opened \(app)."
  case .openURL(let s): return "Opened \(URLComponents(string: s)?.host ?? "the link")."
  case .say(let t), .done(let t): return t
  }
}
