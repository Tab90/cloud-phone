import Foundation

/// Every path the app owns lives under Application Support/ServerHost.
enum AppPaths {
    static let fm = FileManager.default

    static var supportDirectory: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        return base.appendingPathComponent("ServerHost", isDirectory: true)
    }

    static var runtimeDirectory: URL { supportDirectory.appendingPathComponent("runtime", isDirectory: true) }
    static var serverDirectory: URL { supportDirectory.appendingPathComponent("server", isDirectory: true) }
    static var pluginsDirectory: URL { serverDirectory.appendingPathComponent("plugins", isDirectory: true) }
    static var tempDirectory: URL { supportDirectory.appendingPathComponent("tmp", isDirectory: true) }
    static var toolsDirectory: URL { supportDirectory.appendingPathComponent("tools", isDirectory: true) }

    static var paperJar: URL { serverDirectory.appendingPathComponent("paper.jar") }
    static var eulaFile: URL { serverDirectory.appendingPathComponent("eula.txt") }
    static var propertiesFile: URL { serverDirectory.appendingPathComponent("server.properties") }
    static var geyserConfig: URL { pluginsDirectory.appendingPathComponent("Geyser-Spigot/config.yml") }
    static var geyserJar: URL { pluginsDirectory.appendingPathComponent("Geyser-Spigot.jar") }
    static var floodgateJar: URL { pluginsDirectory.appendingPathComponent("floodgate-spigot.jar") }
    static var viaVersionJar: URL { pluginsDirectory.appendingPathComponent("ViaVersion.jar") }
    static var viaBackwardsJar: URL { pluginsDirectory.appendingPathComponent("ViaBackwards.jar") }
    static var viaVersionDisabled: URL { pluginsDirectory.appendingPathComponent("ViaVersion.jar.disabled") }
    static var viaBackwardsDisabled: URL { pluginsDirectory.appendingPathComponent("ViaBackwards.jar.disabled") }
    static var pinggyBinary: URL { toolsDirectory.appendingPathComponent("pinggy") }
    static var consoleHistoryFile: URL { supportDirectory.appendingPathComponent("console-history.log") }

    static func ensureDirectories() {
        for url in [supportDirectory, runtimeDirectory, serverDirectory, pluginsDirectory, tempDirectory, toolsDirectory] {
            try? fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    /// Finds the `bin/java` executable inside the extracted runtime.
    static func javaBinary() -> URL? {
        guard fm.fileExists(atPath: runtimeDirectory.path) else { return nil }
        guard let enumerator = fm.enumerator(at: runtimeDirectory,
                                             includingPropertiesForKeys: [.isRegularFileKey],
                                             options: [.skipsHiddenFiles]) else { return nil }
        for case let url as URL in enumerator {
            if url.lastPathComponent == "java",
               url.deletingLastPathComponent().lastPathComponent == "bin" {
                return url
            }
        }
        return nil
    }

    static var isInstalled: Bool {
        javaBinary() != nil && fm.fileExists(atPath: paperJar.path)
    }
}

/// Small persistent flags kept in UserDefaults.
enum StateStore {
    private static let defaults = UserDefaults.standard

    /// Bedrock cross-play (Geyser + Floodgate). On by default.
    static var crossPlayEnabled: Bool {
        get {
            guard defaults.object(forKey: "crossPlayEnabled") != nil else { return true }
            return defaults.bool(forKey: "crossPlayEnabled")
        }
        set { defaults.set(newValue, forKey: "crossPlayEnabled") }
    }

    static var bedrockPort: Int {
        get {
            let value = defaults.integer(forKey: "bedrockPort")
            return value == 0 ? 19132 : value
        }
        set { defaults.set(newValue, forKey: "bedrockPort") }
    }

    static var paperVersion: String? {
        get { defaults.string(forKey: "paperVersion") }
        set { defaults.set(newValue, forKey: "paperVersion") }
    }

    /// ViaVersion + ViaBackwards let clients of other Minecraft versions join. On by default.
    static var versionCompatEnabled: Bool {
        get {
            guard defaults.object(forKey: "versionCompatEnabled") != nil else { return true }
            return defaults.bool(forKey: "versionCompatEnabled")
        }
        set { defaults.set(newValue, forKey: "versionCompatEnabled") }
    }

    /// Public tunnel (Pinggy) so friends can join through NAT. On by default.
    static var tunnelEnabled: Bool {
        get {
            guard defaults.object(forKey: "tunnelEnabled") != nil else { return true }
            return defaults.bool(forKey: "tunnelEnabled")
        }
        set { defaults.set(newValue, forKey: "tunnelEnabled") }
    }

    /// Auto-restart after a crash and resume when the app returns. On by default.
    static var keepAliveEnabled: Bool {
        get {
            guard defaults.object(forKey: "keepAliveEnabled") != nil else { return true }
            return defaults.bool(forKey: "keepAliveEnabled")
        }
        set { defaults.set(newValue, forKey: "keepAliveEnabled") }
    }
}
