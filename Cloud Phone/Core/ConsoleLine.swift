import Foundation

struct ConsoleLine: Identifiable, Equatable {
    enum Kind: Equatable {
        case info, warning, error, command, system, join
    }

    let id = UUID()
    let text: String
    let kind: Kind

    static func classify(_ raw: String) -> Kind {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty { return .info }
        let upper = line.uppercased()
        if upper.contains("[ERROR]") || upper.contains("ERROR") || upper.contains("SEVERE")
            || upper.contains("FATAL") || upper.contains("EXCEPTION")
            || line.hasPrefix("at ") || line.hasPrefix("\tat ")
            || upper.contains("CAUSED BY:") {
            return .error
        }
        if upper.contains("WARN") { return .warning }
        return .info
    }

    /// Removes ANSI escape codes and the `[12:34:56 INFO]:` style log prefix.
    static func clean(_ raw: String) -> String {
        var line = raw
        line = line.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        if let range = line.range(of: #"^\[\d{2}:\d{2}:\d{2}(?: [A-Z]+)?\]:? ?"#, options: .regularExpression) {
            line.removeSubrange(range)
        } else if let range = line.range(of: #"^\[\d{2}:\d{2}:\d{2}\] \[[^\]]+\]: ?"#, options: .regularExpression) {
            line.removeSubrange(range)
        }
        return line
    }
}
