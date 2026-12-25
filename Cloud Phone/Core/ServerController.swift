import Foundation
import Combine

@MainActor
final class ServerController: ObservableObject {
    enum RunState: Equatable {
        case stopped, starting, running, stopping
    }

    @Published private(set) var installed = false
    @Published private(set) var runState: RunState = .stopped
    @Published private(set) var isInstalling = false
    @Published private(set) var installTitle = "Preparing server"
    @Published private(set) var installFraction: Double?
    @Published private(set) var installError: String?

    @Published private(set) var lines: [ConsoleLine] = []
    @Published private(set) var players: [String] = []
    @Published private(set) var commandHistory: [String] = []

    @Published private(set) var settings = ServerSettings(properties: .defaultProperties)
    @Published private(set) var javaPort = 25565
    @Published private(set) var startedAt: Date?
    @Published private(set) var restartRequired = false
    @Published private(set) var lastExitCode: Int32?
    @Published private(set) var paperVersion = StateStore.paperVersion

    @Published var crossPlayEnabled = StateStore.crossPlayEnabled
    @Published private(set) var bedrockPort = StateStore.bedrockPort
    @Published private(set) var crossPlayWorking = false
    @Published private(set) var crossPlayError: String?

    @Published var versionCompatEnabled = StateStore.versionCompatEnabled
    @Published private(set) var versionCompatWorking = false
    @Published private(set) var versionCompatError: String?

    @Published var tunnelEnabled = StateStore.tunnelEnabled
    @Published private(set) var tunnelWorking = false
    @Published private(set) var tunnelError: String?
    @Published private(set) var tunnelAddress: String?
    @Published private(set) var bedrockTunnelAddress: String?
    @Published private(set) var bedrockTunnelError: String?
    @Published private(set) var bedrockMappedAddress: String?
    @Published private(set) var webTunnelURL: String?
    @Published private(set) var webTunnelError: String?
    @Published private(set) var webTunnelWorking = false

    @Published var keepAliveEnabled = StateStore.keepAliveEnabled
    @Published private(set) var restartAttempts = 0

    @Published private(set) var serverPid: pid_t?

    @Published private(set) var localIP: String?
    @Published private(set) var publicIP: String?
    @Published private(set) var reachability: NetworkInfo.Reachability = .unknown

    let monitor: SystemMonitor

    private var process: ChildProcess?
    private var stdoutBuffer = Data()
    private var tunnelProcesses: [TunnelKind: ChildProcess] = [:]
    private var tunnelBuffers: [TunnelKind: Data] = [:]
    private var tunnelRestartTasks: [TunnelKind: Task<Void, Never>] = [:]
    private var tunnelRestartCounts: [TunnelKind: Int] = [:]
    private var tunnelLogs: [TunnelKind: [String]] = [:]
    private var helperInstallTask: Task<Void, Error>?
    private var webServer: WebServer?
    private var webServerPort: UInt16 { 8090 }
    private var keepAliveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var consoleSaveTask: Task<Void, Never>?
    private var userStoppedManually = false
    private var startInProgress = false
    private var autoInstallStarted = false
    private var autoStartAttempted = false
    private var lastInstallReport = ""
    private var pendingRestart = false
    private var stopTimeoutTask: Task<Void, Never>?

    init() {
        monitor = SystemMonitor()
    }

    // MARK: - Bootstrap

    func bootstrap() {
        AppPaths.ensureDirectories()
        installed = AppPaths.isInstalled
        let props = ServerProperties.load(from: AppPaths.propertiesFile)
        settings = ServerSettings(properties: props)
        javaPort = settings.port
        paperVersion = StateStore.paperVersion
        localIP = NetworkInfo.localIPv4()
        loadConsoleHistoryIfNeeded()
        monitor.start()
        startWebServerIfNeeded()
        startHeartbeat()
        if tunnelEnabled {
            Task { await startWebTunnelIfNeeded() }
        }
        Diagnostics.report("launch", console: lines, extra: diagnosticsInfo())
    }

    /// Tells the deployed web dashboard (GitHub Pages) which address the phone's
    /// dashboard tunnel currently has, so the stable site can find this phone.
    private func startHeartbeat() {
        guard heartbeatTask == nil else { return }
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard let self else { return }
                if self.tunnelEnabled, self.webTunnelURL != nil {
                    Diagnostics.report("heartbeat", console: [], extra: self.diagnosticsInfo())
                }
            }
        }
    }

    func autoInstallIfNeeded() {
        guard !installed, !isInstalling, !autoInstallStarted else { return }
        autoInstallStarted = true
        Task { await install() }
    }

    func autoStartIfNeeded() {
        guard installed, runState == .stopped, !isInstalling, !autoStartAttempted else { return }
        autoStartAttempted = true
        Task { await start() }
    }

    func diagnosticsInfo(extra: [String: String] = [:]) -> [String: String] {
        var info = extra
        info["installed"] = installed ? "1" : "0"
        info["runState"] = String(describing: runState)
        info["javaBinary"] = AppPaths.javaBinary()?.path ?? "missing"
        info["paperJar"] = FileManager.default.fileExists(atPath: AppPaths.paperJar.path) ? "yes" : "no"
        info["javaPort"] = String(javaPort)
        info["crossPlay"] = crossPlayEnabled ? "1" : "0"
        info["bedrockPort"] = String(bedrockPort)
        info["localIP"] = localIP ?? "nil"
        info["publicIP"] = publicIP ?? "nil"
        info["paperVersion"] = paperVersion ?? "nil"
        info["lastExitCode"] = lastExitCode.map(String.init) ?? "nil"
        info["versionCompat"] = versionCompatEnabled ? "1" : "0"
        info["tunnelEnabled"] = tunnelEnabled ? "1" : "0"
        info["tunnel"] = tunnelAddress ?? "off"
        info["bedrockTunnel"] = bedrockTunnelAddress ?? "off"
        info["bedrockMapped"] = bedrockMappedAddress ?? "nil"
        info["keepAlive"] = keepAliveEnabled ? "1" : "0"
        info["restartAttempts"] = String(restartAttempts)
        info["web"] = webTunnelURL ?? "off"
        return info
    }

    var isBusy: Bool { runState != .stopped }

    // MARK: - Install

    func install() async {
        guard !isInstalling else { return }
        isInstalling = true
        installError = nil
        installTitle = "Preparing server"
        installFraction = nil
        lastInstallReport = ""
        appendSystem("First-time setup: Java \(ServerInstaller.javaMajor) runtime + latest Paper server")
        Diagnostics.report("install_start", console: lines, extra: diagnosticsInfo())

        do {
            try await ServerInstaller.install { [weak self] title, fraction in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.installTitle = title
                    if let fraction { self.installFraction = fraction }
                    if title != self.lastInstallReport {
                        self.lastInstallReport = title
                        self.diagnosticsInfoSetProgress(title: title, fraction: fraction)
                    }
                }
            }
            installFraction = 1
            let props = ServerProperties.load(from: AppPaths.propertiesFile)
            settings = ServerSettings(properties: props)
            javaPort = settings.port
            paperVersion = StateStore.paperVersion
            installed = AppPaths.isInstalled
            appendSystem("Setup complete — Java \(ServerInstaller.javaMajor) and Paper \(paperVersion ?? "") installed.")
            appendSystem("Starting the server…")
            Diagnostics.report("install_done", console: lines, extra: diagnosticsInfo())
            if crossPlayEnabled {
                await prepareCrossPlayIfNeeded()
            }
        } catch {
            installError = error.localizedDescription
            appendError("Setup failed: \(error.localizedDescription)")
            Diagnostics.report("install_failed", console: lines,
                               extra: diagnosticsInfo(extra: ["error": error.localizedDescription]))
        }
        isInstalling = false
        if installed && installError == nil {
            autoStartIfNeeded()
        }
    }

    private func diagnosticsInfoSetProgress(title: String, fraction: Double?) {
        Diagnostics.report("install_progress", console: lines,
                           extra: diagnosticsInfo(extra: ["title": title,
                                                          "fraction": fraction.map { String(format: "%.2f", $0) } ?? "nil"]))
    }

    // MARK: - Server lifecycle

    func start() async {
        guard installed else { return }
        guard !startInProgress else { return }
        guard runState == .stopped || runState == .stopping else { return }
        guard let java = AppPaths.javaBinary() else {
            installed = false
            return
        }
        startInProgress = true
        defer { startInProgress = false }
        userStoppedManually = false

        try? ServerInstaller.createDefaultFiles()
        let props = ServerProperties.load(from: AppPaths.propertiesFile)
        settings = ServerSettings(properties: props)
        javaPort = settings.port

        if crossPlayEnabled {
            await prepareCrossPlayIfNeeded()
            do {
                try ServerInstaller.writeGeyserConfig(bedrockPort: bedrockPort, javaPort: javaPort)
            } catch {
                appendError("Could not write Geyser config: \(error.localizedDescription)")
            }
        }

        applyVersionCompatPluginState()
        if versionCompatEnabled {
            await prepareVersionCompatIfNeeded()
            applyVersionCompatPluginState()
        }
        bedrockMappedAddress = nil

        let child = ChildProcess()
        child.onOutput = { [weak self] data in
            DispatchQueue.main.async {
                self?.ingestOutput(data)
            }
        }
        child.onExit = { [weak self] code in
            DispatchQueue.main.async {
                self?.handleTermination(code: code)
            }
        }
        let arguments = [
            "-Xms256M",
            "-Xmx1536M",
            "-XX:+UseG1GC",
            "-Dfile.encoding=UTF-8",
            "-Djava.awt.headless=true",
            "-Dterminal.jline=false",
            "-Dterminal.ansi=false",
            "-Djava.io.tmpdir=\(AppPaths.tempDirectory.path)",
            "-Duser.home=\(AppPaths.supportDirectory.path)",
            "-Djava.util.prefs.userRoot=\(AppPaths.supportDirectory.path)",
            "-jar", AppPaths.paperJar.path,
            "nogui"
        ]

        process = child
        stdoutBuffer.removeAll()
        pendingRestart = false
        startedAt = Date()
        lastExitCode = nil
        restartRequired = false
        runState = .starting

        appendSystem("Starting Paper \(paperVersion ?? "") — Java port \(javaPort)\(crossPlayEnabled ? ", Bedrock port \(bedrockPort)" : "")")
        if crossPlayEnabled {
            appendSystem("Cross-play is on: Bedrock players join on port \(bedrockPort) via Geyser + Floodgate.")
        }

        do {
            try child.run(executable: java, arguments: arguments, workingDirectory: AppPaths.serverDirectory)
            serverPid = child.pid
            monitor.serverPid = child.pid
            Diagnostics.report("spawn_ok", console: lines,
                               extra: diagnosticsInfo(extra: ["pid": String(child.pid),
                                                              "chdir": child.appliedWorkingDirectory ? "1" : "0",
                                                              "executable": java.path]))
            if tunnelEnabled {
                await startTunnelIfNeeded()
            }
        } catch {
            process = nil
            runState = .stopped
            startedAt = nil
            appendError("Could not launch Java: \(error.localizedDescription)")
            appendError("Running a Java server works in the iOS Simulator (the cloud phone).")
            Diagnostics.report("spawn_failed", console: lines,
                               extra: diagnosticsInfo(extra: ["error": error.localizedDescription,
                                                              "executable": java.path]))
        }
    }

    func stop() {
        guard let process else { return }
        guard runState == .running || runState == .starting || runState == .stopping else { return }
        userStoppedManually = true
        keepAliveTask?.cancel()
        keepAliveTask = nil
        restartAttempts = 0
        stopServerTunnels()
        if runState != .stopping {
            runState = .stopping
            appendSystem("Stopping server…")
        }
        if process.isRunning {
            writeStdin("stop")
        }
        stopTimeoutTask?.cancel()
        stopTimeoutTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard !Task.isCancelled else { return }
            guard let self else { return }
            if self.process?.isRunning == true {
                self.appendSystem("Server did not stop in time — terminating it.")
                self.process?.terminate()
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled else { return }
                if self.process?.isRunning == true {
                    self.process?.forceKill()
                }
            }
        }
    }

    func restart() {
        guard installed else { return }
        let active = runState == .running || runState == .starting || runState == .stopping
        if active {
            pendingRestart = true
            if runState != .stopping { stop() }
        } else {
            Task { await start() }
        }
    }

    private func writeStdin(_ text: String) {
        process?.writeLine(text)
    }

    private func handleTermination(code: Int32) {
        stopTimeoutTask?.cancel()
        stopTimeoutTask = nil
        let wasStopping = runState == .stopping
        if wasStopping || code == 0 {
            appendSystem("Server stopped.")
        } else {
            appendError("Server exited unexpectedly (exit code \(code)).")
        }
        lastExitCode = code
        runState = .stopped
        startedAt = nil
        players = []
        serverPid = nil
        monitor.serverPid = nil
        process = nil
        bedrockMappedAddress = nil
        stopServerTunnels()
        Diagnostics.report("exit", console: lines,
                           extra: diagnosticsInfo(extra: ["code": String(code), "wasStopping": wasStopping ? "1" : "0"]))
        if pendingRestart {
            pendingRestart = false
            Task { await self.start() }
        } else if !wasStopping, code != 0, keepAliveEnabled, installed {
            scheduleKeepAliveRestart(reason: "exit code \(code)")
        }
    }

    // MARK: - Keep alive & console history

    func setKeepAliveEnabled(_ enabled: Bool) {
        keepAliveEnabled = enabled
        StateStore.keepAliveEnabled = enabled
        if !enabled {
            keepAliveTask?.cancel()
            keepAliveTask = nil
        } else if installed, runState == .stopped, !isInstalling, userStoppedManually == false {
            Task { await start() }
        }
    }

    /// Called when the app becomes active again: re-check the server and restore it.
    func handleForeground() {
        bootstrap()
        Diagnostics.report("foreground", console: lines, extra: diagnosticsInfo())
        guard installed, keepAliveEnabled, !isInstalling else { return }
        if runState == .stopped && !userStoppedManually {
            restartAttempts = 0
            appendSystem("Back in the foreground — server was not running, starting it again…")
            Task { await start() }
        } else if runState == .running, tunnelEnabled {
            Task { await startTunnelIfNeeded() }
        }
    }

    private func scheduleKeepAliveRestart(reason: String) {
        keepAliveTask?.cancel()
        restartAttempts += 1
        let attempt = restartAttempts
        if attempt > 20 {
            appendSystem("Auto-restart paused after 20 attempts — press Start server to try again.")
            return
        }
        let delay = min(30, 4 + attempt * 2)
        appendSystem("Server exited unexpectedly (\(reason)) — restarting in \(delay)s (attempt \(attempt))…")
        Diagnostics.report("keepalive_restart", console: lines,
                           extra: diagnosticsInfo(extra: ["attempt": String(attempt), "delay": String(delay)]))
        keepAliveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
            guard !Task.isCancelled else { return }
            guard let self else { return }
            if self.keepAliveEnabled, self.runState == .stopped, self.installed, !self.userStoppedManually {
                self.appendSystem("Auto-restart attempt \(attempt): starting the server…")
                await self.start()
            }
        }
    }

    private func scheduleConsoleSave() {
        consoleSaveTask?.cancel()
        consoleSaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.saveConsoleHistory()
        }
    }

    private func saveConsoleHistory() {
        let snapshot = lines.suffix(250)
        var text = ""
        for line in snapshot {
            let tag: String
            switch line.kind {
            case .info: tag = "info"
            case .warning: tag = "warn"
            case .error: tag = "err"
            case .command: tag = "cmd"
            case .system: tag = "sys"
            case .join: tag = "join"
            }
            text += tag + "\t" + line.text.replacingOccurrences(of: "\n", with: " ") + "\n"
        }
        let url = AppPaths.consoleHistoryFile
        DispatchQueue.global(qos: .utility).async {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func loadConsoleHistoryIfNeeded() {
        guard lines.isEmpty else { return }
        guard let text = try? String(contentsOf: AppPaths.consoleHistoryFile, encoding: .utf8), !text.isEmpty else { return }
        var loaded: [ConsoleLine] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            guard let tab = raw.firstIndex(of: "\t") else { continue }
            let tag = String(raw[..<tab])
            let body = String(raw[raw.index(after: tab)...])
            let kind: ConsoleLine.Kind
            switch tag {
            case "info": kind = .info
            case "warn": kind = .warning
            case "err": kind = .error
            case "cmd": kind = .command
            case "join": kind = .join
            default: kind = .system
            }
            loaded.append(ConsoleLine(text: body, kind: kind))
        }
        lines = Array(loaded.suffix(250))
    }

    // MARK: - Console

    private func ingestOutput(_ data: Data) {
        stdoutBuffer.append(data)
        while let newline = stdoutBuffer.firstIndex(of: 0x0A) {
            let lineData = stdoutBuffer.subdata(in: stdoutBuffer.startIndex..<newline)
            stdoutBuffer.removeSubrange(stdoutBuffer.startIndex...newline)
            if let text = String(data: lineData, encoding: .utf8) {
                ingest(line: text.trimmingCharacters(in: CharacterSet(charactersIn: "\r")))
            }
        }
        if stdoutBuffer.count > 2_000_000 { stdoutBuffer.removeAll() }
    }

    private func ingest(line raw: String) {
        let line = ConsoleLine.clean(raw)
        if line.trimmingCharacters(in: .whitespaces).isEmpty { return }

        appendLine(ConsoleLine(text: line, kind: ConsoleLine.classify(line)))

        if runState == .starting, line.contains("Done ("), line.contains("For help") {
            runState = .running
            restartAttempts = 0
            keepAliveTask?.cancel()
            keepAliveTask = nil
            announceJoinAddresses()
            Diagnostics.report("running", console: lines, extra: diagnosticsInfo())
        }

        if line.contains("STUN discovery"), let range = line.range(of: #"maps this host to \d+\.\d+\.\d+\.\d+:\d+"#, options: .regularExpression) {
            let mapped = String(line[range]).replacingOccurrences(of: "maps this host to ", with: "")
            if bedrockMappedAddress != mapped {
                bedrockMappedAddress = mapped
                Diagnostics.report("bedrock_stun", console: lines, extra: diagnosticsInfo(extra: ["mapped": mapped]))
            }
        }

        if let range = line.range(of: " joined the game") {
            let name = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            if isValidPlayerName(name) { addPlayer(name) }
        } else if let range = line.range(of: " logged in with entity id") {
            let prefix = String(line[..<range.lowerBound])
            let name = prefix.split(separator: "[").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
            if isValidPlayerName(name) { addPlayer(name) }
        } else if let range = line.range(of: " left the game") {
            let name = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            removePlayer(name)
        } else if let range = line.range(of: " lost connection") {
            let name = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            removePlayer(name)
        }
    }

    private func isValidPlayerName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 24 else { return false }
        return !name.contains(" ") && !name.contains(":") && !name.contains("[")
    }

    private func addPlayer(_ name: String) {
        if !players.contains(name) { players.append(name) }
    }

    private func removePlayer(_ name: String) {
        players.removeAll { $0 == name }
    }

    func sendCommand(_ command: String) {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard runState == .running || runState == .starting, process != nil else {
            appendError("Server is not running — start it to send commands.")
            return
        }
        appendLine(ConsoleLine(text: "> \(trimmed)", kind: .command))
        writeStdin(trimmed)
        if commandHistory.last != trimmed {
            commandHistory.append(trimmed)
            if commandHistory.count > 100 { commandHistory.removeFirst(commandHistory.count - 100) }
        }
    }

    func clearConsole() {
        lines.removeAll()
        scheduleConsoleSave()
    }

    private func appendLine(_ line: ConsoleLine) {
        lines.append(line)
        if lines.count > 1200 { lines.removeFirst(lines.count - 1200) }
        scheduleConsoleSave()
    }

    func appendSystem(_ text: String) {
        appendLine(ConsoleLine(text: text, kind: .system))
    }

    private func appendError(_ text: String) {
        appendLine(ConsoleLine(text: text, kind: .error))
    }

    private func appendJoin(_ text: String) {
        appendLine(ConsoleLine(text: text, kind: .join))
    }

    /// Prints the current join addresses right when the server finishes starting.
    private func announceJoinAddresses() {
        appendJoin("Server is running — join now:")
        if let tunnel = tunnelAddress {
            appendJoin("  Java: \(tunnel)")
        } else if let ip = localIP {
            appendJoin("  Java (local network only until the tunnel is up): \(ip):\(javaPort)")
        }
        if let bedrock = bedrockTunnelAddress {
            appendJoin("  Bedrock: \(bedrock)")
        } else if crossPlayEnabled {
            appendJoin("  Bedrock: waiting for the Bedrock tunnel…")
        }
        if let web = webTunnelURL {
            appendJoin("  Web dashboard: \(web)")
        }
    }

    // MARK: - Settings

    func saveSettings(_ newSettings: ServerSettings) {
        var props = ServerProperties.load(from: AppPaths.propertiesFile)
        newSettings.apply(to: &props)
        do {
            try props.write(to: AppPaths.propertiesFile)
            settings = ServerSettings(properties: props)
            javaPort = settings.port
            if runState == .running || runState == .starting || runState == .stopping {
                restartRequired = true
            }
            appendSystem("server.properties saved.")
        } catch {
            appendError("Could not save settings: \(error.localizedDescription)")
        }
    }

    // MARK: - Cross-play

    func setCrossPlayEnabled(_ enabled: Bool) async {
        crossPlayEnabled = enabled
        StateStore.crossPlayEnabled = enabled
        crossPlayError = nil
        if enabled {
            await prepareCrossPlayIfNeeded()
            markRestartIfRunning()
        } else {
            markRestartIfRunning()
        }
    }

    func setBedrockPort(_ port: Int) {
        let clamped = min(65535, max(1024, port))
        bedrockPort = clamped
        StateStore.bedrockPort = clamped
        markRestartIfRunning()
        if crossPlayEnabled {
            try? ServerInstaller.writeGeyserConfig(bedrockPort: clamped, javaPort: javaPort)
        }
    }

    func prepareCrossPlayIfNeeded() async {
        let fm = FileManager.default
        let hasPlugins = fm.fileExists(atPath: AppPaths.geyserJar.path)
            && fm.fileExists(atPath: AppPaths.floodgateJar.path)
        if hasPlugins || crossPlayWorking { return }
        crossPlayWorking = true
        crossPlayError = nil
        installTitle = "Installing cross-play (Geyser + Floodgate)"
        installFraction = 0
        appendSystem("Downloading Geyser and Floodgate…")
        do {
            try await ServerInstaller.installCrossPlay { [weak self] title, fraction in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.installTitle = title
                    if let fraction { self.installFraction = fraction }
                }
            }
            try ServerInstaller.writeGeyserConfig(bedrockPort: bedrockPort, javaPort: javaPort)
            appendSystem("Cross-play ready — Bedrock players join port \(bedrockPort).")
            Diagnostics.report("crossplay_done", console: lines, extra: diagnosticsInfo())
            markRestartIfRunning()
        } catch {
            crossPlayError = error.localizedDescription
            appendError("Cross-play setup failed: \(error.localizedDescription)")
            Diagnostics.report("crossplay_failed", console: lines,
                               extra: diagnosticsInfo(extra: ["error": error.localizedDescription]))
        }
        crossPlayWorking = false
    }

    private func markRestartIfRunning() {
        if runState == .running || runState == .starting { restartRequired = true }
    }

    // MARK: - Version compatibility (ViaVersion + ViaBackwards)

    func setVersionCompatEnabled(_ enabled: Bool) async {
        versionCompatEnabled = enabled
        StateStore.versionCompatEnabled = enabled
        versionCompatError = nil
        applyVersionCompatPluginState()
        if enabled {
            await prepareVersionCompatIfNeeded()
            applyVersionCompatPluginState()
        }
        markRestartIfRunning()
    }

    func prepareVersionCompatIfNeeded() async {
        let fm = FileManager.default
        let hasPlugins = fm.fileExists(atPath: AppPaths.viaVersionJar.path)
            && fm.fileExists(atPath: AppPaths.viaBackwardsJar.path)
        if hasPlugins || versionCompatWorking { return }
        versionCompatWorking = true
        versionCompatError = nil
        appendSystem("Setting up version compatibility (ViaVersion + ViaBackwards)…")
        do {
            try await ServerInstaller.installVersionCompat { [weak self] title, fraction in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.installTitle = title
                    if let fraction { self.installFraction = fraction }
                }
            }
            appendSystem("Version compatibility ready — clients on other versions can join.")
            Diagnostics.report("versioncompat_done", console: lines, extra: diagnosticsInfo())
            markRestartIfRunning()
        } catch {
            versionCompatError = error.localizedDescription
            appendError("Version compatibility setup failed: \(error.localizedDescription)")
            Diagnostics.report("versioncompat_failed", console: lines,
                               extra: diagnosticsInfo(extra: ["error": error.localizedDescription]))
        }
        versionCompatWorking = false
    }

    /// Enables or disables the ViaVersion / ViaBackwards jars by renaming them to `.disabled`.
    private func applyVersionCompatPluginState() {
        let fm = FileManager.default
        let pairs = [
            (AppPaths.viaVersionJar, AppPaths.viaVersionDisabled),
            (AppPaths.viaBackwardsJar, AppPaths.viaBackwardsDisabled)
        ]
        for (active, disabled) in pairs {
            if versionCompatEnabled {
                if !fm.fileExists(atPath: active.path), fm.fileExists(atPath: disabled.path) {
                    try? fm.moveItem(at: disabled, to: active)
                }
            } else if fm.fileExists(atPath: active.path) {
                try? fm.moveItem(at: active, to: disabled)
            }
        }
    }

    // MARK: - Tunnel (Pinggy)

    enum TunnelKind: Hashable {
        case java, bedrock, web
    }

    func setTunnelEnabled(_ enabled: Bool) async {
        tunnelEnabled = enabled
        StateStore.tunnelEnabled = enabled
        tunnelError = nil
        bedrockTunnelError = nil
        webTunnelError = nil
        if enabled {
            await startWebTunnelIfNeeded()
            if runState == .running || runState == .starting {
                await startTunnelIfNeeded()
            }
        } else {
            stopAllTunnels()
        }
    }

    private func ensureTunnelHelper() async throws {
        if FileManager.default.isExecutableFile(atPath: AppPaths.pinggyBinary.path) { return }
        if let existing = helperInstallTask {
            try await existing.value
            return
        }
        let task = Task { [weak self] in
            try await ServerInstaller.installTunnelHelper { title, fraction in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.installTitle = title
                    if let fraction { self.installFraction = fraction }
                }
            }
        }
        helperInstallTask = task
        defer { helperInstallTask = nil }
        try await task.value
    }

    func startWebTunnelIfNeeded() async {
        guard tunnelEnabled else { return }
        if webTunnelURL != nil || tunnelProcess(for: .web) != nil || webTunnelWorking { return }
        webTunnelWorking = true
        webTunnelError = nil
        do {
            try await ensureTunnelHelper()
        } catch {
            webTunnelWorking = false
            webTunnelError = "Could not download the tunnel helper: \(error.localizedDescription)"
            return
        }
        webTunnelWorking = false
        guard tunnelEnabled, webTunnelURL == nil, tunnelProcess(for: .web) == nil else { return }
        launchTunnel(.web)
    }

    func startTunnelIfNeeded() async {
        guard tunnelEnabled else { return }
        guard runState == .running || runState == .starting else {
            tunnelError = "Start the server first"
            return
        }
        let needsJava = tunnelAddress == nil && tunnelProcess(for: .java) == nil
        let needsBedrock = crossPlayEnabled && bedrockTunnelAddress == nil && tunnelProcess(for: .bedrock) == nil
        guard needsJava || needsBedrock else { return }
        guard !tunnelWorking else { return }
        tunnelWorking = true
        tunnelError = nil
        bedrockTunnelError = nil
        do {
            try await ensureTunnelHelper()
        } catch {
            tunnelWorking = false
            tunnelError = "Could not download the tunnel helper: \(error.localizedDescription)"
            appendError(tunnelError ?? "")
            return
        }
        tunnelWorking = false
        guard tunnelEnabled, runState == .running || runState == .starting else { return }
        if tunnelAddress == nil, tunnelProcess(for: .java) == nil {
            launchTunnel(.java)
        }
        if crossPlayEnabled, bedrockTunnelAddress == nil, tunnelProcess(for: .bedrock) == nil {
            launchTunnel(.bedrock)
        }
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 40_000_000_000)
            guard let self else { return }
            if self.crossPlayEnabled, self.bedrockTunnelAddress == nil {
                Diagnostics.report("tunnel_pending", console: self.lines,
                                   extra: self.diagnosticsInfo(extra: ["kind": "udp",
                                                                       "log": self.tunnelLogText(.bedrock)]))
            }
        }
    }

    private func launchTunnel(_ kind: TunnelKind) {
        let binary = AppPaths.pinggyBinary
        guard FileManager.default.isExecutableFile(atPath: binary.path) else {
            setTunnelError("Tunnel helper missing", for: kind)
            return
        }
        let child = ChildProcess()
        setTunnelBuffer(Data(), for: kind)
        child.onOutput = { [weak self] data in
            DispatchQueue.main.async {
                self?.ingestTunnelOutput(data, kind: kind)
            }
        }
        child.onExit = { [weak self] code in
            DispatchQueue.main.async {
                self?.handleTunnelExit(code: code, kind: kind)
            }
        }
        setTunnelProcess(child, for: kind)
        setTunnelAddress(nil, for: kind)
        let arguments: [String]
        switch kind {
        case .java:
            arguments = ["--type", "tcp", "-l", "\(javaPort)"]
            appendSystem("Opening public tunnel for port \(javaPort)…")
        case .bedrock:
            arguments = ["-p", "443", "-R0:127.0.0.1:\(bedrockPort)", "udp@free.pinggy.io"]
            appendSystem("Opening Bedrock tunnel for UDP port \(bedrockPort)…")
        case .web:
            arguments = ["-l", "http://localhost:\(webServerPort)"]
            appendSystem("Opening web dashboard tunnel…")
        }
        // Each Pinggy tunnel gets its own home directory so each runs its own daemon.
        let homeName: String
        switch kind {
        case .java: homeName = "pinggy-java"
        case .bedrock: homeName = "pinggy-bedrock"
        case .web: homeName = "pinggy-web"
        }
        let tunnelHome = AppPaths.supportDirectory.appendingPathComponent(homeName, isDirectory: true)
        try? FileManager.default.createDirectory(at: tunnelHome, withIntermediateDirectories: true)
        do {
            try child.run(executable: binary, arguments: arguments, workingDirectory: AppPaths.supportDirectory,
                          environmentOverrides: ["HOME": tunnelHome.path])
        } catch {
            setTunnelProcess(nil, for: kind)
            setTunnelError("Could not launch the tunnel: \(error.localizedDescription)", for: kind)
            appendError("Tunnel failed to launch: \(error.localizedDescription)")
        }
    }

    private func ingestTunnelOutput(_ data: Data, kind: TunnelKind) {
        var buffer = tunnelBuffer(for: kind)
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<newline)
            buffer.removeSubrange(buffer.startIndex...newline)
            if let text = String(data: lineData, encoding: .utf8) {
                ingestTunnelText(text, kind: kind)
            }
        }
        if let text = String(data: buffer, encoding: .utf8) {
            ingestTunnelText(text, kind: kind)
        }
        if buffer.count > 200_000 { buffer.removeAll() }
        setTunnelBuffer(buffer, for: kind)
    }

    private func ingestTunnelText(_ raw: String, kind: TunnelKind) {
        let text = raw.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
        let cleaned = text.replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty {
            appendTunnelLog(String(cleaned.prefix(160)), kind: kind)
        }

        var address: String?
        switch kind {
        case .java, .bedrock:
            let scheme = kind == .java ? "tcp" : "udp"
            if let range = text.range(of: "\(scheme)://[A-Za-z0-9.\\-]+:\\d+", options: .regularExpression) {
                address = String(text[range]).replacingOccurrences(of: "\(scheme)://", with: "")
            }
        case .web:
            address = firstWebURL(in: text)
        }
        guard let found = address, found != tunnelAddress(for: kind) else { return }
        setTunnelAddress(found, for: kind)
        setTunnelRestartCount(0, for: kind)

        switch kind {
        case .java:
            appendSystem("Public Java tunnel online: \(found) → port \(javaPort)")
            if runState == .running { appendJoin("  Java: \(found)") }
        case .bedrock:
            appendSystem("Public Bedrock tunnel online: \(found) → UDP port \(bedrockPort)")
            if runState == .running { appendJoin("  Bedrock: \(found)") }
        case .web:
            appendSystem("Web dashboard online: \(found)")
            appendJoin("  Web dashboard: \(found)")
        }
        Diagnostics.report("tunnel_online", console: lines,
                           extra: diagnosticsInfo(extra: ["kind": kindName(kind), "tunnel": found]))
    }

    private func firstWebURL(in text: String) -> String? {
        guard let range = text.range(of: "https://[A-Za-z0-9.\\-]+\\.(?:pinggy\\.net|pinggy-free\\.link|pinggy\\.link)",
                                      options: [.regularExpression, .caseInsensitive]) else { return nil }
        let url = String(text[range])
        if url.lowercased().contains("dashboard") { return nil }
        return url
    }

    private func kindName(_ kind: TunnelKind) -> String {
        switch kind {
        case .java: return "tcp"
        case .bedrock: return "udp"
        case .web: return "web"
        }
    }

    private func handleTunnelExit(code: Int32, kind: TunnelKind) {
        setTunnelProcess(nil, for: kind)
        Diagnostics.report("tunnel_exit", console: lines,
                           extra: diagnosticsInfo(extra: ["kind": kindName(kind),
                                                          "code": String(code),
                                                          "log": tunnelLogText(kind)]))
        let wasOnline = tunnelAddress(for: kind) != nil
        if wasOnline {
            switch kind {
            case .java: appendSystem("Public Java tunnel closed (code \(code)).")
            case .bedrock: appendSystem("Public Bedrock tunnel closed (code \(code)).")
            case .web: appendSystem("Web dashboard tunnel closed (code \(code)).")
            }
        }
        setTunnelAddress(nil, for: kind)
        guard tunnelEnabled else { return }
        if kind != .web {
            guard runState == .running || runState == .starting else { return }
            if kind == .bedrock && !crossPlayEnabled { return }
        }
        let count = tunnelRestartCount(for: kind)
        guard count < 50 else { return }
        setTunnelRestartCount(count + 1, for: kind)
        tunnelRestartTask(for: kind)?.cancel()
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            guard let self else { return }
            if self.tunnelEnabled,
               self.tunnelProcess(for: kind) == nil,
               self.tunnelAddress(for: kind) == nil {
                if kind == .web {
                    self.launchTunnel(.web)
                } else if self.runState == .running || self.runState == .starting {
                    if kind == .bedrock && !self.crossPlayEnabled { return }
                    self.launchTunnel(kind)
                }
            }
        }
        setTunnelRestartTask(task, for: kind)
    }

    private func stopAllTunnels() {
        tunnelWorking = false
        webTunnelWorking = false
        for kind in [TunnelKind.java, .bedrock, .web] {
            stopTunnelProcess(kind)
        }
    }

    private func stopServerTunnels() {
        tunnelWorking = false
        stopTunnelProcess(.java)
        stopTunnelProcess(.bedrock)
    }

    private func stopTunnelProcess(_ kind: TunnelKind) {
        tunnelRestartTask(for: kind)?.cancel()
        setTunnelRestartTask(nil, for: kind)
        if let process = tunnelProcess(for: kind) {
            process.terminate()
            Task { [weak process] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                if process?.isRunning == true { process?.forceKill() }
            }
        }
    }

    // Per-kind storage helpers

    private func tunnelProcess(for kind: TunnelKind) -> ChildProcess? {
        tunnelProcesses[kind]
    }

    private func setTunnelProcess(_ process: ChildProcess?, for kind: TunnelKind) {
        if let process { tunnelProcesses[kind] = process } else { tunnelProcesses.removeValue(forKey: kind) }
    }

    private func tunnelBuffer(for kind: TunnelKind) -> Data {
        tunnelBuffers[kind] ?? Data()
    }

    private func setTunnelBuffer(_ data: Data, for kind: TunnelKind) {
        tunnelBuffers[kind] = data
    }

    private func tunnelAddress(for kind: TunnelKind) -> String? {
        switch kind {
        case .java: return tunnelAddress
        case .bedrock: return bedrockTunnelAddress
        case .web: return webTunnelURL
        }
    }

    private func setTunnelAddress(_ address: String?, for kind: TunnelKind) {
        switch kind {
        case .java: tunnelAddress = address
        case .bedrock: bedrockTunnelAddress = address
        case .web: webTunnelURL = address
        }
    }

    private func tunnelRestartCount(for kind: TunnelKind) -> Int {
        tunnelRestartCounts[kind] ?? 0
    }

    private func setTunnelRestartCount(_ value: Int, for kind: TunnelKind) {
        tunnelRestartCounts[kind] = value
    }

    private func tunnelRestartTask(for kind: TunnelKind) -> Task<Void, Never>? {
        tunnelRestartTasks[kind]
    }

    private func setTunnelRestartTask(_ task: Task<Void, Never>?, for kind: TunnelKind) {
        if let task { tunnelRestartTasks[kind] = task } else { tunnelRestartTasks.removeValue(forKey: kind) }
    }

    private func setTunnelError(_ message: String?, for kind: TunnelKind) {
        switch kind {
        case .java: tunnelError = message
        case .bedrock: bedrockTunnelError = message
        case .web: webTunnelError = message
        }
    }

    private func appendTunnelLog(_ line: String, kind: TunnelKind) {
        var log = tunnelLogs[kind] ?? []
        log.append(line)
        if log.count > 14 { log.removeFirst(log.count - 14) }
        tunnelLogs[kind] = log
    }

    private func tunnelLogText(_ kind: TunnelKind) -> String {
        (tunnelLogs[kind] ?? []).suffix(10).joined(separator: " | ")
    }

    // MARK: - Web dashboard server & API

    func startWebServerIfNeeded() {
        guard webServer == nil else { return }
        let server = WebServer(port: webServerPort)
        server.handler = { [weak self] request, respond in
            guard let self else {
                respond(WebServer.Response(status: 503, contentType: "text/plain; charset=utf-8", body: Data("offline".utf8)))
                return
            }
            Task { @MainActor in
                respond(self.handleWebRequest(request))
            }
        }
        do {
            try server.start()
            webServer = server
        } catch {
            appendError("Web dashboard server failed to start: \(error.localizedDescription)")
        }
    }

    private func kindTag(_ kind: ConsoleLine.Kind) -> String {
        switch kind {
        case .info: return "info"
        case .warning: return "warn"
        case .error: return "err"
        case .command: return "cmd"
        case .system: return "sys"
        case .join: return "join"
        }
    }

    private func jsonResponse(_ object: Any, status: Int = 200) -> WebServer.Response {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        return WebServer.Response(status: status, contentType: "application/json; charset=utf-8", body: data)
    }

    private func parseJSONBody(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func statePayload() -> [String: Any] {
        var state: [String: Any] = [
            "installed": installed,
            "state": String(describing: runState),
            "restartRequired": restartRequired,
            "motd": settings.motd,
            "paperVersion": paperVersion ?? "",
            "players": players,
            "javaPort": javaPort,
            "bedrockPort": bedrockPort,
            "crossPlay": crossPlayEnabled,
            "versionCompat": versionCompatEnabled,
            "keepAlive": keepAliveEnabled,
            "tunnelEnabled": tunnelEnabled,
            "restartAttempts": restartAttempts,
            "installTitle": installTitle,
            "isInstalling": isInstalling,
            "installError": installError ?? NSNull(),
            "tunnel": tunnelAddress ?? NSNull(),
            "bedrockTunnel": bedrockTunnelAddress ?? NSNull(),
            "webUrl": webTunnelURL ?? NSNull(),
            "localIP": localIP ?? NSNull(),
            "publicIP": publicIP ?? NSNull(),
            "settings": [
                "motd": settings.motd,
                "difficulty": settings.difficulty,
                "gamemode": settings.gamemode,
                "maxPlayers": settings.maxPlayers,
                "viewDistance": settings.viewDistance,
                "onlineMode": settings.onlineMode,
                "port": settings.port,
                "seed": settings.seed,
                "pvp": settings.pvp,
                "whiteList": settings.whiteList
            ],
            "console": lines.suffix(160).map { line -> [String: String] in
                ["k": kindTag(line.kind), "t": line.text]
            }
        ]
        state["installFraction"] = installFraction.map { $0 as Any } ?? NSNull()
        state["uptime"] = startedAt.map { Int(Date().timeIntervalSince($0)) } ?? NSNull()
        let m = monitor
        state["performance"] = [
            "cpu": m.cpuUsage,
            "cores": m.cpuCores,
            "ramUsed": Double(m.ramUsed),
            "ramTotal": Double(m.ramTotal),
            "storageTotal": Double(m.storageTotal),
            "storageFree": Double(m.storageFree),
            "appData": Double(m.appDataSize),
            "netDown": m.networkDownRate,
            "netUp": m.networkUpRate,
            "serverRss": Double(m.serverRSS),
            "serverCpu": m.serverCPU,
            "cpuHistory": m.cpuHistory,
            "ramHistory": m.ramHistory,
            "serverCpuHistory": m.serverCpuHistory,
            "serverRssHistory": m.serverRssHistory,
            "downHistory": m.downHistory,
            "upHistory": m.upHistory
        ]
        return state
    }

    private func handleWebRequest(_ request: WebServer.Request) -> WebServer.Response {
        let path = request.path
        let method = request.method
        if method == "OPTIONS" {
            return WebServer.Response(status: 204, contentType: "text/plain", body: Data())
        }
        if method == "GET", path == "/" || path == "/index.html" {
            return WebServer.Response(status: 200, contentType: "text/html; charset=utf-8", body: Data(WebDashboard.html.utf8))
        }
        if method == "GET", path == "/api/state" {
            return jsonResponse(statePayload())
        }
        if method == "POST", path == "/api/start" {
            Task { await start() }
            return jsonResponse(["ok": true])
        }
        if method == "POST", path == "/api/stop" {
            stop()
            return jsonResponse(["ok": true])
        }
        if method == "POST", path == "/api/restart" {
            restart()
            return jsonResponse(["ok": true])
        }

        guard path.hasPrefix("/api/") else {
            return WebServer.Response(status: 404, contentType: "text/plain; charset=utf-8", body: Data("Not found".utf8))
        }
        let json = parseJSONBody(request.body)

        switch (method, path) {
        case ("POST", "/api/command"):
            let command = (json["command"] as? String) ?? String(decoding: request.body, as: UTF8.self)
            sendCommand(command)
            return jsonResponse(["ok": true])
        case ("POST", "/api/player"):
            if let name = json["name"] as? String, let action = json["action"] as? String,
               ["op", "deop", "kick", "ban", "pardon"].contains(action) {
                sendCommand("\(action) \(name)")
                return jsonResponse(["ok": true])
            }
            return jsonResponse(["ok": false, "error": "bad request"], status: 400)
        case ("POST", "/api/toggle"):
            guard let name = json["name"] as? String else { return jsonResponse(["ok": false, "error": "bad request"], status: 400) }
            switch name {
            case "crossPlay":
                let value = (json["value"] as? Bool) ?? false
                Task { await setCrossPlayEnabled(value) }
            case "versionCompat":
                let value = (json["value"] as? Bool) ?? false
                Task { await setVersionCompatEnabled(value) }
            case "tunnel":
                let value = (json["value"] as? Bool) ?? false
                Task { await setTunnelEnabled(value) }
            case "keepAlive":
                let value = (json["value"] as? Bool) ?? false
                setKeepAliveEnabled(value)
            case "bedrockPort":
                if let value = json["value"] as? Int { setBedrockPort(value) }
            default:
                return jsonResponse(["ok": false, "error": "unknown toggle"], status: 400)
            }
            return jsonResponse(["ok": true])
        case ("POST", "/api/settings"):
            var updated = settings
            if let value = json["motd"] as? String { updated.motd = value }
            if let value = json["difficulty"] as? String, ServerSettings.difficultyOptions.contains(value) { updated.difficulty = value }
            if let value = json["gamemode"] as? String, ServerSettings.gamemodeOptions.contains(value) { updated.gamemode = value }
            if let value = json["maxPlayers"] as? Int, (1...500).contains(value) { updated.maxPlayers = value }
            if let value = json["viewDistance"] as? Int, (3...32).contains(value) { updated.viewDistance = value }
            if let value = json["onlineMode"] as? Bool { updated.onlineMode = value }
            if let value = json["port"] as? Int, (1024...65535).contains(value) { updated.port = value }
            if let value = json["seed"] as? String { updated.seed = value }
            if let value = json["pvp"] as? Bool { updated.pvp = value }
            if let value = json["whiteList"] as? Bool { updated.whiteList = value }
            saveSettings(updated)
            return jsonResponse(["ok": true])
        case ("GET", "/api/files"):
            return listFilesResponse(relativePath: request.query["path"] ?? "")
        case ("GET", "/api/file"):
            return readFileResponse(relativePath: request.query["path"] ?? "")
        case ("PUT", "/api/file"):
            return writeFileResponse(relativePath: request.query["path"] ?? "", body: request.body)
        case ("POST", "/api/files/create"):
            guard let relative = json["path"] as? String, let url = resolveServerPath(relative) else {
                return jsonResponse(["ok": false, "error": "bad path"], status: 400)
            }
            let isDirectory = (json["dir"] as? Bool) ?? false
            do {
                if isDirectory {
                    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
                } else {
                    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    guard FileManager.default.createFile(atPath: url.path, contents: Data()) else {
                        return jsonResponse(["ok": false, "error": "could not create file"], status: 500)
                    }
                }
                return jsonResponse(["ok": true])
            } catch {
                return jsonResponse(["ok": false, "error": error.localizedDescription], status: 500)
            }
        case ("POST", "/api/files/rename"):
            guard let from = json["from"] as? String, let to = json["to"] as? String,
                  let fromURL = resolveServerPath(from), let toURL = resolveServerPath(to) else {
                return jsonResponse(["ok": false, "error": "bad path"], status: 400)
            }
            do {
                try FileManager.default.moveItem(at: fromURL, to: toURL)
                return jsonResponse(["ok": true])
            } catch {
                return jsonResponse(["ok": false, "error": error.localizedDescription], status: 500)
            }
        case ("POST", "/api/files/delete"):
            guard let relative = json["path"] as? String, !relative.isEmpty,
                  let url = resolveServerPath(relative) else {
                return jsonResponse(["ok": false, "error": "bad path"], status: 400)
            }
            do {
                try FileManager.default.removeItem(at: url)
                return jsonResponse(["ok": true])
            } catch {
                return jsonResponse(["ok": false, "error": error.localizedDescription], status: 500)
            }
        default:
            return jsonResponse(["ok": false, "error": "not found"], status: 404)
        }
    }

    private func resolveServerPath(_ relative: String) -> URL? {
        let trimmed = relative.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let base = AppPaths.serverDirectory.standardizedFileURL
        if trimmed.isEmpty { return base }
        let url = base.appendingPathComponent(trimmed).standardizedFileURL
        guard url.path == base.path || url.path.hasPrefix(base.path + "/") else { return nil }
        return url
    }

    private func listFilesResponse(relativePath: String) -> WebServer.Response {
        guard let directory = resolveServerPath(relativePath) else {
            return jsonResponse(["ok": false, "error": "bad path"], status: 400)
        }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return jsonResponse(["ok": false, "error": "not a folder"], status: 404)
        }
        do {
            let urls = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [])
            var entries: [[String: Any]] = []
            for url in urls {
                let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                let isDir = values?.isDirectory ?? false
                entries.append([
                    "name": url.lastPathComponent,
                    "dir": isDir,
                    "size": isDir ? 0 : (values?.fileSize ?? 0),
                    "path": relativePath.isEmpty ? url.lastPathComponent : relativePath + "/" + url.lastPathComponent
                ])
            }
            entries.sort { left, right in
                let leftDir = (left["dir"] as? Bool) ?? false
                let rightDir = (right["dir"] as? Bool) ?? false
                if leftDir != rightDir { return leftDir }
                let leftName = (left["name"] as? String) ?? ""
                let rightName = (right["name"] as? String) ?? ""
                return leftName.localizedCaseInsensitiveCompare(rightName) == .orderedAscending
            }
            return jsonResponse(["ok": true, "path": relativePath, "entries": entries])
        } catch {
            return jsonResponse(["ok": false, "error": error.localizedDescription], status: 500)
        }
    }

    private func readFileResponse(relativePath: String) -> WebServer.Response {
        guard !relativePath.isEmpty, let url = resolveServerPath(relativePath) else {
            return jsonResponse(["ok": false, "error": "bad path"], status: 400)
        }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else {
            return jsonResponse(["ok": false, "error": "not a file"], status: 404)
        }
        let binaryExtensions: Set<String> = ["mca", "mcr", "dat", "dat_old", "jar", "zip", "gz", "nbt", "png", "ico", "bin", "class", "so", "dylib", "lock"]
        let attrs = try? fm.attributesOfItem(atPath: url.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        if binaryExtensions.contains(url.pathExtension.lowercased()) || size > 2_000_000 {
            return jsonResponse(["ok": true, "binary": true, "size": size])
        }
        guard let data = try? Data(contentsOf: url),
              let content = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return jsonResponse(["ok": true, "binary": true, "size": size])
        }
        return jsonResponse(["ok": true, "binary": false, "size": size, "content": content])
    }

    private func writeFileResponse(relativePath: String, body: Data) -> WebServer.Response {
        guard !relativePath.isEmpty, let url = resolveServerPath(relativePath) else {
            return jsonResponse(["ok": false, "error": "bad path"], status: 400)
        }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        if fm.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return jsonResponse(["ok": false, "error": "is a folder"], status: 400)
        }
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try body.write(to: url, options: .atomic)
            return jsonResponse(["ok": true])
        } catch {
            return jsonResponse(["ok": false, "error": error.localizedDescription], status: 500)
        }
    }

    // MARK: - Network

    func refreshNetwork() async {
        localIP = NetworkInfo.localIPv4()
        publicIP = await NetworkInfo.publicIPv4()
    }

    func checkReachability() async {
        reachability = .checking
        if publicIP == nil { publicIP = await NetworkInfo.publicIPv4() }
        localIP = NetworkInfo.localIPv4()
        guard let host = publicIP, let port = UInt16(exactly: javaPort) else {
            reachability = .unreachable
            return
        }
        let ok = await NetworkInfo.checkTCP(host: host, port: port)
        reachability = ok ? .reachable : .unreachable
    }
}
