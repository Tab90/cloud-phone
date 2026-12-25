import Foundation

/// Reads and writes Minecraft's `server.properties`.
struct ServerProperties {
    var values: [String: String] = [:]

    static let defaults: [(String, String)] = [
        ("allow-flight", "false"),
        ("difficulty", "easy"),
        ("enable-command-block", "true"),
        ("enforce-secure-profile", "false"),
        ("gamemode", "survival"),
        ("generate-structures", "true"),
        ("hardcore", "false"),
        ("level-name", "world"),
        ("level-seed", ""),
        ("max-players", "20"),
        ("motd", "A Minecraft Server on a Cloud Phone"),
        ("online-mode", "false"),
        ("pvp", "true"),
        ("server-ip", ""),
        ("server-port", "25565"),
        ("spawn-protection", "0"),
        ("view-distance", "10"),
        ("white-list", "false")
    ]

    static var defaultProperties: ServerProperties {
        var props = ServerProperties()
        props.values = Dictionary(uniqueKeysWithValues: defaults)
        return props
    }

    static func load(from url: URL) -> ServerProperties {
        var raw = Dictionary(uniqueKeysWithValues: defaults)
        if let text = try? String(contentsOf: url, encoding: .utf8) {
            for line in text.split(whereSeparator: \.isNewline) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("!") { continue }
                guard let eq = trimmed.firstIndex(of: "=") else { continue }
                let key = trimmed[..<eq].trimmingCharacters(in: .whitespaces)
                let value = trimmed[trimmed.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                if !key.isEmpty { raw[key] = value }
            }
        }
        var props = ServerProperties()
        props.values = raw
        return props
    }

    func write(to url: URL) throws {
        var lines = ["#Minecraft server properties", "#\(Date().description)"]
        for key in values.keys.sorted() {
            lines.append("\(key)=\(values[key] ?? "")")
        }
        try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    subscript(key: String) -> String {
        get { values[key] ?? "" }
        set { values[key] = newValue }
    }

    func int(_ key: String, default fallback: Int) -> Int {
        Int(values[key]?.trimmingCharacters(in: .whitespaces) ?? "") ?? fallback
    }

    func bool(_ key: String, default fallback: Bool) -> Bool {
        switch (values[key] ?? "").lowercased() {
        case "true": return true
        case "false": return false
        default: return fallback
        }
    }
}

/// Typed version of the most important server.properties values for the Settings screen.
struct ServerSettings: Equatable {
    var motd: String
    var difficulty: String
    var gamemode: String
    var maxPlayers: Int
    var viewDistance: Int
    var onlineMode: Bool
    var port: Int
    var seed: String
    var pvp: Bool
    var whiteList: Bool

    static let difficultyOptions = ["peaceful", "easy", "normal", "hard"]
    static let gamemodeOptions = ["survival", "creative", "adventure", "spectator"]

    init(properties: ServerProperties) {
        let motdValue = properties["motd"].trimmingCharacters(in: .whitespaces)
        motd = motdValue.isEmpty ? "A Minecraft Server" : motdValue
        let difficultyValue = properties["difficulty"].lowercased()
        difficulty = ServerSettings.difficultyOptions.contains(difficultyValue) ? difficultyValue : "easy"
        let gamemodeValue = properties["gamemode"].lowercased()
        gamemode = ServerSettings.gamemodeOptions.contains(gamemodeValue) ? gamemodeValue : "survival"
        maxPlayers = max(1, properties.int("max-players", default: 20))
        viewDistance = min(32, max(3, properties.int("view-distance", default: 10)))
        onlineMode = properties.bool("online-mode", default: false)
        port = min(65535, max(1024, properties.int("server-port", default: 25565)))
        seed = properties["level-seed"]
        pvp = properties.bool("pvp", default: true)
        whiteList = properties.bool("white-list", default: false)
    }

    func apply(to properties: inout ServerProperties) {
        let cleanMOTD = motd.trimmingCharacters(in: .whitespacesAndNewlines)
        properties["motd"] = cleanMOTD.isEmpty ? "A Minecraft Server" : cleanMOTD
        properties["difficulty"] = difficulty
        properties["gamemode"] = gamemode
        properties["max-players"] = String(min(500, max(1, maxPlayers)))
        properties["view-distance"] = String(min(32, max(3, viewDistance)))
        properties["online-mode"] = onlineMode ? "true" : "false"
        properties["server-port"] = String(min(65535, max(1024, port)))
        properties["level-seed"] = seed.trimmingCharacters(in: .whitespaces)
        properties["pvp"] = pvp ? "true" : "false"
        properties["white-list"] = whiteList ? "true" : "false"
    }
}
