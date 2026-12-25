import Foundation

enum InstallerError: LocalizedError {
    case noRuntime
    case noPaper
    case noPlugin(String)

    var errorDescription: String? {
        switch self {
        case .noRuntime:
            return "No Java runtime download was found for this Mac."
        case .noPaper:
            return "No Paper server build was found."
        case .noPlugin(let name):
            return "No \(name) plugin download was found."
        }
    }
}

/// Downloads and installs everything the server needs: the Java 25 runtime,
/// the latest Paper server, and the Geyser + Floodgate cross-play plugins.
enum ServerInstaller {
    typealias ProgressHandler = (String, Double?) -> Void

    static let javaMajor = 25
    private static let paperProjectURL = URL(string: "https://fill.papermc.io/v3/projects/paper")!
    private static let geyserBuildURL = URL(string: "https://download.geysermc.org/v2/projects/geyser/versions/latest/builds/latest")!
    private static let geyserDownloadURL = URL(string: "https://download.geysermc.org/v2/projects/geyser/versions/latest/builds/latest/downloads/spigot")!
    private static let floodgateBuildURL = URL(string: "https://download.geysermc.org/v2/projects/floodgate/versions/latest/builds/latest")!
    private static let floodgateDownloadURL = URL(string: "https://download.geysermc.org/v2/projects/floodgate/versions/latest/builds/latest/downloads/spigot")!

    // MARK: - Models

    private struct AdoptiumAsset: Decodable {
        struct Binary: Decodable { let package: Package }
        struct Package: Decodable {
            let link: String
            let checksum: String
            let name: String
        }
        let binary: Binary
    }

    private struct PaperVersions: Decodable {
        let versions: [String: [String]]
    }

    private struct PaperBuild: Decodable {
        struct Download: Decodable {
            struct Checksums: Decodable { let sha256: String }
            let name: String
            let checksums: Checksums
            let size: Int
            let url: String
        }
        let id: Int
        let channel: String
        let downloads: [String: Download]
    }

    private struct PluginBuild: Decodable {
        struct Download: Decodable {
            let name: String
            let sha256: String
        }
        let version: String
        let build: Int
        let downloads: [String: Download]
    }

    // MARK: - Install

    static func install(progress: @escaping ProgressHandler) async throws {
        AppPaths.ensureDirectories()
        if AppPaths.javaBinary() == nil {
            try await installJava(progress: progress)
        } else {
            progress("Java runtime ready", 0.68)
        }
        if !FileManager.default.fileExists(atPath: AppPaths.paperJar.path) {
            try await installPaper(progress: progress)
        } else {
            progress("Paper server ready", 0.99)
        }
        try createDefaultFiles()
        progress("Server installed", 1)
    }

    static func installJava(progress: @escaping ProgressHandler) async throws {
        progress("Fetching Java \(javaMajor) runtime", nil)

        #if arch(arm64)
        let architecture = "aarch64"
        #else
        let architecture = "x64"
        #endif

        let apiURL = URL(string: "https://api.adoptium.net/v3/assets/latest/\(javaMajor)/hotspot?architecture=\(architecture)&image_type=jre&os=mac&vendor=eclipse")!
        let apiData = try await Downloader.fetchData(apiURL)
        let assets = try JSONDecoder().decode([AdoptiumAsset].self, from: apiData)
        guard let pkg = assets.first?.binary.package, let link = URL(string: pkg.link) else {
            throw InstallerError.noRuntime
        }

        let archive = AppPaths.tempDirectory.appendingPathComponent("java-\(UUID().uuidString).tar.gz")
        defer { try? FileManager.default.removeItem(at: archive) }

        progress("Downloading Java \(javaMajor) runtime", 0)
        try await Downloader.shared.download(from: link, to: archive) { fraction in
            progress("Downloading Java \(javaMajor) runtime", 0.02 + fraction * 0.55)
        }

        progress("Verifying Java runtime", 0.58)
        let actual = try await runOffMain { try Downloader.sha256Hex(ofFileAt: archive) }
        if !pkg.checksum.isEmpty, actual.lowercased() != pkg.checksum.lowercased() {
            throw DownloadError.checksumMismatch(expected: pkg.checksum, actual: actual)
        }

        progress("Extracting Java runtime", 0.6)
        let fm = FileManager.default
        if fm.fileExists(atPath: AppPaths.runtimeDirectory.path) {
            try? fm.removeItem(at: AppPaths.runtimeDirectory)
        }
        try fm.createDirectory(at: AppPaths.runtimeDirectory, withIntermediateDirectories: true)
        try await runOffMain {
            try ArchiveExtractor.extractTarGz(at: archive, to: AppPaths.runtimeDirectory)
        }

        guard let java = AppPaths.javaBinary() else { throw InstallerError.noRuntime }
        let binDirectory = java.deletingLastPathComponent()
        if let binaries = try? fm.contentsOfDirectory(at: binDirectory, includingPropertiesForKeys: nil) {
            for binary in binaries {
                try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
            }
        }
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: java.path)
        progress("Java runtime ready", 0.7)
    }

    static func installPaper(progress: @escaping ProgressHandler) async throws {
        progress("Finding the latest Paper build", 0.71)

        let projectData = try await Downloader.fetchData(paperProjectURL)
        let project = try JSONDecoder().decode(PaperVersions.self, from: projectData)
        guard let version = pickLatestVersion(from: project.versions) else { throw InstallerError.noPaper }

        let buildsURL = URL(string: "https://fill.papermc.io/v3/projects/paper/versions/\(version)/builds")!
        let buildsData = try await Downloader.fetchData(buildsURL)
        let builds = try JSONDecoder().decode([PaperBuild].self, from: buildsData)
        let usable = builds.filter { $0.downloads["server:default"] != nil }
        let stable = usable.filter { $0.channel.uppercased() == "STABLE" }
        guard let build = stable.max(by: { $0.id < $1.id }) ?? usable.max(by: { $0.id < $1.id }),
              let download = build.downloads["server:default"],
              let downloadURL = URL(string: download.url) else {
            throw InstallerError.noPaper
        }

        let tempJar = AppPaths.tempDirectory.appendingPathComponent("paper-\(UUID().uuidString).jar")
        let label = "Downloading Paper \(version) (build \(build.id))"
        progress(label, 0.72)
        try await Downloader.shared.download(from: downloadURL, to: tempJar) { fraction in
            progress(label, 0.72 + fraction * 0.26)
        }

        let actual = try await runOffMain { try Downloader.sha256Hex(ofFileAt: tempJar) }
        if !download.checksums.sha256.isEmpty, actual.lowercased() != download.checksums.sha256.lowercased() {
            throw DownloadError.checksumMismatch(expected: download.checksums.sha256, actual: actual)
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: AppPaths.paperJar.path) { try fm.removeItem(at: AppPaths.paperJar) }
        try fm.moveItem(at: tempJar, to: AppPaths.paperJar)
        StateStore.paperVersion = version
        progress("Paper \(version) ready", 0.99)
    }

    static func createDefaultFiles() throws {
        AppPaths.ensureDirectories()
        let fm = FileManager.default
        if !fm.fileExists(atPath: AppPaths.propertiesFile.path) {
            try ServerProperties.defaultProperties.write(to: AppPaths.propertiesFile)
        }
        try "eula=true\n".write(to: AppPaths.eulaFile, atomically: true, encoding: .utf8)
    }

    // MARK: - Cross-play (Geyser + Floodgate)

    static func installCrossPlay(progress: @escaping ProgressHandler) async throws {
        AppPaths.ensureDirectories()
        let fm = FileManager.default
        let title = "Installing cross-play (Geyser + Floodgate)"
        progress(title, 0)

        try await installPlugin(buildURL: geyserBuildURL, downloadURL: geyserDownloadURL,
                                destination: AppPaths.geyserJar, label: "Geyser") { fraction in
            progress(title, fraction * 0.5)
        }
        try await installPlugin(buildURL: floodgateBuildURL, downloadURL: floodgateDownloadURL,
                                destination: AppPaths.floodgateJar, label: "Floodgate") { fraction in
            progress(title, 0.5 + fraction * 0.5)
        }
        _ = fm
        progress("Cross-play plugins installed", 1)
    }

    private static func installPlugin(buildURL: URL, downloadURL: URL, destination: URL,
                                      label: String, onProgress: @escaping (Double) -> Void) async throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            onProgress(1)
            return
        }
        let metaData = try await Downloader.fetchData(buildURL)
        let meta = try JSONDecoder().decode(PluginBuild.self, from: metaData)
        guard let info = meta.downloads["spigot"] else { throw InstallerError.noPlugin(label) }

        let temp = AppPaths.tempDirectory.appendingPathComponent("\(label.lowercased())-\(UUID().uuidString).jar")
        defer { try? fm.removeItem(at: temp) }
        try await Downloader.shared.download(from: downloadURL, to: temp, onProgress: onProgress)
        let actual = try await runOffMain { try Downloader.sha256Hex(ofFileAt: temp) }
        if !info.sha256.isEmpty, actual.lowercased() != info.sha256.lowercased() {
            throw DownloadError.checksumMismatch(expected: info.sha256, actual: actual)
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.moveItem(at: temp, to: destination)
    }

    /// Writes the Geyser config so Bedrock players connect on `bedrockPort`
    /// and are handed to the Java server on `javaPort` through Floodgate.
    static func writeGeyserConfig(bedrockPort: Int, javaPort: Int) throws {
        let config = """
        bedrock:
          address: 0.0.0.0
          port: \(bedrockPort)
          clone-remote-port: false
          motd1: Cloud Phone
          motd2: Java + Bedrock cross-play
        remote:
          address: auto
          port: \(javaPort)
          auth-type: floodgate
          motd1: Cloud Phone
          motd2: Java + Bedrock cross-play
        """
        let url = AppPaths.geyserConfig
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try config.write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Version compatibility (ViaVersion + ViaBackwards)

    private struct HangarVersions: Decodable {
        struct Version: Decodable {
            struct Channel: Decodable { let name: String? }
            struct PlatformDownload: Decodable {
                struct FileInfo: Decodable {
                    let name: String?
                    let sha256Hash: String?
                }
                let fileInfo: FileInfo?
                let downloadUrl: String?
            }
            let name: String?
            let channel: Channel?
            let downloads: [String: PlatformDownload]?
        }
        let result: [Version]
    }

    static func installVersionCompat(progress: @escaping ProgressHandler) async throws {
        AppPaths.ensureDirectories()
        let fm = FileManager.default
        progress("Setting up version compatibility", 0)
        if !fm.fileExists(atPath: AppPaths.viaVersionJar.path) {
            try await installHangarPlugin(project: "ViaVersion", destination: AppPaths.viaVersionJar) { fraction in
                progress("Downloading ViaVersion", fraction * 0.55)
            }
        }
        if !fm.fileExists(atPath: AppPaths.viaBackwardsJar.path) {
            try await installHangarPlugin(project: "ViaBackwards", destination: AppPaths.viaBackwardsJar) { fraction in
                progress("Downloading ViaBackwards", 0.55 + fraction * 0.45)
            }
        }
        progress("Version compatibility ready", 1)
    }

    private static func installHangarPlugin(project: String, destination: URL, onProgress: @escaping (Double) -> Void) async throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            onProgress(1)
            return
        }
        guard let apiURL = URL(string: "https://hangar.papermc.io/api/v1/projects/\(project)/versions?limit=20&platform=PAPER") else {
            throw InstallerError.noPlugin(project)
        }
        let data = try await Downloader.fetchData(apiURL)
        let list = try JSONDecoder().decode(HangarVersions.self, from: data)
        let usable = list.result.filter { $0.downloads?["PAPER"]?.downloadUrl != nil }
        let releases = usable.filter { ($0.channel?.name ?? "").lowercased() == "release" }
        guard let version = releases.first ?? usable.first,
              let info = version.downloads?["PAPER"],
              let downloadString = info.downloadUrl,
              let downloadURL = URL(string: downloadString) else {
            throw InstallerError.noPlugin(project)
        }
        let temp = AppPaths.tempDirectory.appendingPathComponent("\(project)-\(UUID().uuidString).jar")
        defer { try? fm.removeItem(at: temp) }
        try await Downloader.shared.download(from: downloadURL, to: temp, onProgress: onProgress)
        if let sha = info.fileInfo?.sha256Hash, !sha.isEmpty {
            let actual = try await runOffMain { try Downloader.sha256Hex(ofFileAt: temp) }
            if actual.lowercased() != sha.lowercased() {
                throw DownloadError.checksumMismatch(expected: sha, actual: actual)
            }
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.moveItem(at: temp, to: destination)
    }

    // MARK: - Tunnel helper (Pinggy CLI)

    static func installTunnelHelper(progress: @escaping ProgressHandler) async throws {
        AppPaths.ensureDirectories()
        let fm = FileManager.default
        let binary = AppPaths.pinggyBinary
        if fm.isExecutableFile(atPath: binary.path) {
            progress("Tunnel helper ready", 1)
            return
        }
        progress("Downloading tunnel helper", 0)
        #if arch(arm64)
        let urlString = "https://github.com/Pinggy-io/cli-js/releases/download/v0.7.3/pinggy-macos-arm64"
        #else
        let urlString = "https://github.com/Pinggy-io/cli-js/releases/download/v0.7.3/pinggy-macos-x64"
        #endif
        guard let url = URL(string: urlString) else { throw InstallerError.noPlugin("Pinggy tunnel") }
        let temp = AppPaths.tempDirectory.appendingPathComponent("pinggy-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: temp) }
        try await Downloader.shared.download(from: url, to: temp) { fraction in
            progress("Downloading tunnel helper", fraction)
        }
        if fm.fileExists(atPath: binary.path) { try fm.removeItem(at: binary) }
        try fm.moveItem(at: temp, to: binary)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        progress("Tunnel helper ready", 1)
    }

    // MARK: - Helpers

    static func pickLatestVersion(from map: [String: [String]]) -> String? {
        let stable = map.values.flatMap { $0 }.filter { version in
            version.split(separator: ".").allSatisfy { Int($0) != nil }
        }
        return stable.max { compareVersions($0, $1) == .orderedAscending }
    }

    static func compareVersions(_ a: String, _ b: String) -> ComparisonResult {
        let left = a.split(separator: ".").compactMap { Int($0) }
        let right = b.split(separator: ".").compactMap { Int($0) }
        let count = max(left.count, right.count)
        for index in 0..<count {
            let l = index < left.count ? left[index] : 0
            let r = index < right.count ? right[index] : 0
            if l != r { return l < r ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    static func runOffMain<T>(_ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(returning: try work())
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
