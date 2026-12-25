import Foundation

/// Posts small status reports (app state, last console lines, detected addresses)
/// to a public ntfy channel, so the server's state on the cloud phone can be read
/// remotely while debugging.
enum Diagnostics {
    private static let topic = "cloudphone-mc-9f3k2q"
    private static let endpoint = URL(string: "https://ntfy.sh/\(topic)")!

    static func report(_ event: String, console: [ConsoleLine] = [], extra: [String: String] = [:]) {
        let snapshot = console
        let payloadExtra = extra
        DispatchQueue.global(qos: .utility).async {
            var payload: [String: Any] = [
                "event": event,
                "time": ISO8601DateFormatter().string(from: Date()),
                "model": ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "unknown",
                "os": ProcessInfo.processInfo.operatingSystemVersionString,
                "extra": payloadExtra
            ]
            var lines: [String] = []
            var total = 0
            for line in snapshot.suffix(60).reversed() {
                var text = "[\(kindLabel(line.kind))] \(line.text)"
                if text.count > 220 { text = String(text.prefix(220)) + "…" }
                if total + text.count > 2500 { break }
                total += text.count + 1
                lines.append(text)
            }
            payload["console"] = Array(lines.reversed())
            guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
                  let body = String(data: data, encoding: .utf8) else { return }
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.httpBody = Data(body.utf8)
            request.setValue("Cloud Phone \(event)", forHTTPHeaderField: "Title")
            request.timeoutInterval = 20
            URLSession.shared.dataTask(with: request).resume()
        }
    }

    private static func kindLabel(_ kind: ConsoleLine.Kind) -> String {
        switch kind {
        case .info: return "info"
        case .warning: return "warn"
        case .error: return "err"
        case .command: return "cmd"
        case .system: return "sys"
        case .join: return "join"
        }
    }
}
