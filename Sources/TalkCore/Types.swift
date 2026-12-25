// The contract between the parts of Flisk Control. Pure Swift: no AppKit, no network, no Accessibility here.
import Foundation

/// One thing on screen the person could act on, read from Accessibility. Never holds the value of a password field.
public struct Element: Sendable, Equatable {
  public let id: Int            // 1-based, valid only inside its Screen
  public let role: String       // short and plain: button, field, link, menu, checkbox, tab, row, text
  public let label: String      // at most 60 characters, one line
  public let value: String      // at most 60 characters, "" when empty; "(hidden)" for a secure field
  public let secure: Bool
  public let focused: Bool
  public let local: Bool        // stays on this Mac: the person can click it by name, the AI is never told about it
  public init(id: Int, role: String, label: String, value: String = "", secure: Bool = false, focused: Bool = false, local: Bool = false) {
    self.id = id; self.role = role; self.label = label; self.value = value; self.secure = secure; self.focused = focused; self.local = local
  }
}

/// The front app as text. This, the request and the step history are all that can leave the Mac.
public struct Screen: Sendable, Equatable {
  public let app: String
  public let bundleID: String
  public let window: String
  public let elements: [Element]
  public let page: String       // address of the web page in front, without its query; "" outside a browser. Never sent to the AI
  public let ready: Bool        // false: a browser has just started and its page could not be read yet
  public init(app: String, bundleID: String, window: String, elements: [Element], page: String = "", ready: Bool = true) {
    self.app = app; self.bundleID = bundleID; self.window = window; self.elements = elements; self.page = page; self.ready = ready
  }
  public func element(_ id: Int) -> Element? { elements.first { $0.id == id } }
}

public enum Direction: String, Sendable { case up, down, left, right }

public enum Action: Sendable, Equatable {
  case click(Int)
  case type(text: String, into: Int?)      // into nil: the focused field
  case press(String)                       // "return", "cmd+t", "escape"
  case scroll(Direction)
  case open(app: String)
  case openURL(String)                     // http and https only
  case say(String)                         // an answer, shown and (if on) spoken; changes nothing
  case done(String)                        // the task is finished; the text says what happened
}

public enum Verdict: Sendable, Equatable {
  case allow
  case confirm(String)                     // ask the person, with this plain question
  case refuse(String)                      // never do it, and say this
}

/// One finished step, told back to the model on the next turn.
public struct Step: Sendable, Equatable {
  public let action: Action
  public let result: String                // "ok" or a short plain reason it failed
  public init(action: Action, result: String) { self.action = action; self.result = result }
}

public protocol ScreenReader: Sendable { func read() async throws -> Screen }
/// Runs one action against the elements of the most recent read(). Throws TalkError with a plain message.
public protocol ActionRunner: Sendable { func run(_ action: Action, on screen: Screen) async throws }
public protocol Brain: Sendable { func next(request: String, screen: Screen, history: [Step]) async throws -> [Action] }

public enum TalkEvent: Sendable, Equatable {
  case thinking, asking(Action), acting(Action), said(String), finished(String), failed(String), stopped
}

public struct TalkError: Error, Sendable, Equatable, LocalizedError {
  public let message: String
  public init(_ message: String) { self.message = message }
  public var errorDescription: String? { message }
}
