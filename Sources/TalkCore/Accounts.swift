// The person's AI accounts, which Flisk Inference keeps (ADR 0019). Every request carries the Flisk key and goes to Flisk only.
import Foundation

public enum Accounts {
  public static let origin = "https://inference.flisk.si"

  private static func send(_ path: String, _ method: String, key: String, body: [String: Any]? = nil, session: URLSession) async -> Data? {
    guard !key.isEmpty, let url = URL(string: origin + "/v1/ai-accounts" + path) else { return nil }
    var req = URLRequest(url: url, timeoutInterval: 20)
    req.httpMethod = method
    req.setValue("Bearer " + key, forHTTPHeaderField: "authorization")
    if let body {
      req.setValue("application/json", forHTTPHeaderField: "content-type")
      req.httpBody = try? JSONSerialization.data(withJSONObject: body)
    }
    guard let (data, r) = try? await session.data(for: req, delegate: SameHost(origin: url)),
          (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
    return data
  }

  /// Hands a key the person pasted to Flisk, which keeps it from then on. false: it was not taken.
  public static func save(_ account: String, key own: String, flisk: String, session: URLSession = .shared) async -> Bool {
    await send("/" + account, "PUT", key: flisk, body: ["key": own], session: session) != nil
  }

  public static func remove(_ account: String, flisk: String, session: URLSession = .shared) async -> Bool {
    await send("/" + account, "DELETE", key: flisk, session: session) != nil
  }

  /// Whether a sign-in is over, from one answer of the list: true connected, false refused or ran out, nil still open.
  public static func outcome(_ account: String, in data: Data, sawWaiting: inout Bool) -> Bool? {
    guard let list = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]],
          let row = list.first(where: { $0["provider"] as? String == account }) else { return nil }
    if row["state"] as? String == "waiting" { sawWaiting = true; return nil }
    if row["connected"] as? Bool == true { return true }
    return sawWaiting ? false : nil
  }

  /// Flisk takes the person's yes only when the list is read, so read it until the sign-in is over (15 minutes at most).
  public static func finish(_ account: String, flisk: String, session: URLSession = .shared) async -> Bool {
    var sawWaiting = false
    for _ in 0..<180 {
      do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return false }
      if let data = await send("", "GET", key: flisk, session: session),
         let over = outcome(account, in: data, sawWaiting: &sawWaiting) { return over }
    }
    return false
  }

  /// The page where the person signs in at the service. Only a page of Flisk's own is ever returned.
  public static func connectPage(_ account: String, flisk: String, session: URLSession = .shared) async -> URL? {
    guard let data = await send("", "GET", key: flisk, session: session),
          let list = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["data"] as? [[String: Any]],
          let text = list.first(where: { $0["provider"] as? String == account })?["connect"] as? String,
          text.hasPrefix(origin + "/connect/") else { return nil }
    return URL(string: text)
  }
}
