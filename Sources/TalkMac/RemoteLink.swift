// The connection from this Mac to the relay. It only goes out, so no port is opened on the Mac or the router.
import Foundation

public final class RemoteLink: @unchecked Sendable {
  private let url: URL
  private let onAsk: @Sendable (Data) async -> Data?
  private let onState: @Sendable (Bool) -> Void
  private let lock = NSLock()
  private var socket: URLSessionWebSocketTask?
  private var loop: Task<Void, Never>?

  /// `onAsk` gets one sealed request and gives the sealed answer, or nil to stay silent.
  public init(relay: URL, room: String, onAsk: @escaping @Sendable (Data) async -> Data?, onState: @escaping @Sendable (Bool) -> Void) {
    var c = URLComponents(url: relay.appendingPathComponent("remote/v1/\(room)/host"), resolvingAgainstBaseURL: false)!
    c.scheme = c.scheme == "http" ? "ws" : "wss"
    url = c.url!; self.onAsk = onAsk; self.onState = onState
  }

  public func start() { loop = Task { await run() } }
  public func stop() {
    loop?.cancel()
    lock.withLock { socket }?.cancel(with: .goingAway, reason: nil)
  }

  /// Connects again after a network change, waiting a little longer each time.
  private func run() async {
    var wait = 1.0
    while !Task.isCancelled {
      let ws = URLSession.shared.webSocketTask(with: url)
      ws.maximumMessageSize = 7 * 1024 * 1024
      lock.withLock { socket = ws }
      if Task.isCancelled { return }                 // stop() may have run before the socket was stored
      ws.resume()
      let up = Date()
      let pings = Task { [onState] in
        while !Task.isCancelled {
          ws.sendPing { error in if error == nil { onState(true) } else { ws.cancel() } }
          try? await Task.sleep(for: .seconds(25))
        }
      }
      do {
        while !Task.isCancelled {
          guard case .data(let d) = try await ws.receive(), d.count > 16 else { continue }
          let box = Data(d.dropFirst(16))
          if let answer = await onAsk(box) { try await ws.send(.data(Data(d.prefix(16)) + answer)) }
        }
      } catch {}
      pings.cancel(); ws.cancel()
      if Task.isCancelled { return }
      onState(false)
      wait = Date().timeIntervalSince(up) > 60 ? 1 : min(wait * 2, 30)
      try? await Task.sleep(for: .seconds(wait))
    }
  }
}
