import SwiftUI
import UIKit

struct DashboardView: View {
    @EnvironmentObject private var controller: ServerController
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        if controller.installed {
                            StatusCard()
                            PerformanceCard()
                            ConsoleCard()
                            PlayersCard()
                            CrossPlayCard()
                            VersionCompatCard()
                            KeepAliveCard()
                            QuickLinks()
                        } else {
                            SetupCard()
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("Cloud Phone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .task {
                controller.bootstrap()
                controller.autoInstallIfNeeded()
                controller.autoStartIfNeeded()
                await controller.refreshNetwork()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    controller.handleForeground()
                }
            }
        }
        .environmentObject(controller.monitor)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Setup

struct SetupCard: View {
    @EnvironmentObject private var controller: ServerController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Theme.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("First-time setup")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text("Java \(ServerInstaller.javaMajor) runtime + Paper server")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            if controller.isInstalling {
                VStack(alignment: .leading, spacing: 10) {
                    if let fraction = controller.installFraction {
                        ProgressView(value: min(max(fraction, 0), 1))
                            .tint(Theme.accent)
                    } else {
                        ProgressView()
                            .tint(Theme.accent)
                    }
                    HStack {
                        Text(controller.installTitle)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        Spacer()
                        if let fraction = controller.installFraction {
                            Text("\(Int(fraction * 100))%")
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                    Text("The runtime and server download straight onto the cloud phone. Nothing is needed on your side.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            } else {
                if let error = controller.installError {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Setup failed")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.red)
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                Button {
                    Task { await controller.install() }
                } label: {
                    Label("Set up server", systemImage: "arrow.down.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Text("Downloads the Java \(ServerInstaller.javaMajor) runtime (~55 MB), the latest Paper server (~55 MB), then creates the server folder with a default server.properties and accepts the Minecraft EULA (eula.txt).")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(16)
        .cardBackground()
    }
}

// MARK: - Status

struct StatusCard: View {
    @EnvironmentObject private var controller: ServerController

    private var stateColor: Color {
        switch controller.runState {
        case .stopped: return Color(white: 0.58)
        case .starting, .stopping: return Theme.orange
        case .running: return Theme.green
        }
    }

    private var stateText: String {
        switch controller.runState {
        case .stopped: return "Stopped"
        case .starting: return "Starting…"
        case .running: return "Running"
        case .stopping: return "Stopping…"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: "server.rack")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Theme.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Paper \(controller.paperVersion ?? "")")
                        .font(.headline)
                        .foregroundStyle(.white)
                    Text(controller.settings.motd)
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(stateColor)
                    .frame(width: 8, height: 8)
                Text(stateText)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(stateColor)
                if controller.runState == .running, let started = controller.startedAt {
                    Text("·")
                        .foregroundStyle(Theme.textSecondary)
                    TimelineView(.periodic(from: started, by: 1)) { context in
                        Text(uptimeString(from: started, to: context.date))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                Spacer()
                if controller.crossPlayEnabled {
                    Label("Java + Bedrock", systemImage: "arrow.triangle.swap")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.green.opacity(0.12), in: Capsule())
                }
            }

            HStack(spacing: 8) {
                StatChip(title: "Players", value: "\(controller.players.count)/\(controller.settings.maxPlayers)")
                StatChip(title: "Java port", value: "\(controller.javaPort)")
                if controller.crossPlayEnabled {
                    StatChip(title: "Bedrock port", value: "\(controller.bedrockPort)")
                }
            }

            if controller.restartRequired {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.clockwise.circle.fill")
                        .foregroundStyle(Theme.orange)
                    Text("Restart to apply changes")
                        .font(.footnote)
                        .foregroundStyle(.white)
                    Spacer()
                    Button("Restart") { controller.restart() }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.orange)
                }
                .padding(10)
                .background(Theme.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            Button {
                if controller.runState == .stopped {
                    Task { await controller.start() }
                } else {
                    controller.stop()
                }
            } label: {
                HStack(spacing: 8) {
                    if controller.runState == .starting || controller.runState == .stopping {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: controller.runState == .stopped ? "play.fill" : "stop.fill")
                    }
                    Text(controller.runState == .stopped ? "Start server" : "Stop server")
                        .font(.headline)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    controller.runState == .stopped ? Theme.green : Theme.red,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .cardBackground()
    }

    private func uptimeString(from start: Date, to now: Date) -> String {
        let total = max(0, Int(now.timeIntervalSince(start)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 { return String(format: "%dh %02dm %02ds", hours, minutes, seconds) }
        if minutes > 0 { return String(format: "%dm %02ds", minutes, seconds) }
        return "\(seconds)s"
    }
}

struct StatChip: View {
    let title: String
    let value: String

    var body: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Theme.cardSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Console

struct ConsoleCard: View {
    @EnvironmentObject private var controller: ServerController
    @State private var command = ""
    @State private var showHistory = false

    private let suggestions = [
        "say Hello!", "list", "time set day", "weather clear", "gamemode creative @s",
        "op ", "whitelist add ", "kick ", "ban ", "give @s diamond 64", "save-all"
    ]

    private var trimmedCommand: String {
        command.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredSuggestions: [String] {
        let query = trimmedCommand.lowercased()
        guard !query.isEmpty else { return [] }
        return Array(
            suggestions
                .filter { $0.lowercased().hasPrefix(query) && $0.lowercased() != query }
                .prefix(4)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Console", systemImage: "terminal.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    showHistory = true
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(controller.commandHistory.isEmpty ? Theme.textSecondary.opacity(0.4) : Theme.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .disabled(controller.commandHistory.isEmpty)

                Button {
                    controller.clearConsole()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ConsoleAddressBar()

            ConsoleOutputView()

            VStack(spacing: 8) {
                if !filteredSuggestions.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(filteredSuggestions, id: \.self) { suggestion in
                                Button {
                                    if suggestion.hasSuffix(" ") {
                                        command = suggestion
                                    } else {
                                        command = suggestion
                                        send()
                                    }
                                } label: {
                                    Text(suggestion.trimmingCharacters(in: .whitespaces))
                                        .font(.caption.monospaced())
                                        .foregroundStyle(Theme.cyan)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Theme.cyan.opacity(0.12), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 14)
                    }
                }

                HStack(spacing: 8) {
                    Text(">")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.green)
                    TextField(
                        controller.runState == .stopped ? "Start the server to send commands" : "Type a command…",
                        text: $command
                    )
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(.white)
                    .tint(Theme.accent)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit { send() }
                    .disabled(controller.runState == .stopped)

                    Button {
                        send()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 22))
                            .foregroundStyle(
                                trimmedCommand.isEmpty || controller.runState == .stopped
                                    ? Theme.textSecondary.opacity(0.5)
                                    : Theme.accent
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(trimmedCommand.isEmpty || controller.runState == .stopped)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Theme.cardSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .padding(.top, 6)
        }
        .cardBackground()
        .sheet(isPresented: $showHistory) {
            CommandHistoryView { picked in
                command = picked
                showHistory = false
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func send() {
        let text = trimmedCommand
        guard !text.isEmpty else { return }
        controller.sendCommand(text)
        command = ""
    }
}

struct ConsoleOutputView: View {
    @EnvironmentObject private var controller: ServerController

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    if controller.lines.isEmpty {
                        Text("Console output appears here.")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary.opacity(0.7))
                            .padding(.top, 4)
                    }
                    ForEach(controller.lines) { line in
                        Text(line.text)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(color(for: line.kind))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear.frame(height: 1).id("consoleBottom")
                }
                .padding(10)
            }
            .frame(height: 300)
            .background(Theme.console, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.05), lineWidth: 1)
            )
            .padding(.horizontal, 12)
            .onChange(of: controller.lines.count) { _, _ in
                withAnimation(.easeOut(duration: 0.1)) {
                    proxy.scrollTo("consoleBottom", anchor: .bottom)
                }
            }
        }
    }

    private func color(for kind: ConsoleLine.Kind) -> Color {
        switch kind {
        case .info: return Color(white: 0.78)
        case .warning: return Theme.orange
        case .error: return Theme.red
        case .command: return Theme.cyan
        case .system: return Theme.violet
        case .join: return Theme.green
        }
    }
}

struct CommandHistoryView: View {
    @EnvironmentObject private var controller: ServerController
    let onPick: (String) -> Void

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                if controller.commandHistory.isEmpty {
                    Text("No commands sent yet")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(controller.commandHistory.reversed().enumerated()), id: \.offset) { _, item in
                                Button {
                                    onPick(item)
                                } label: {
                                    HStack {
                                        Text("> \(item)")
                                            .font(.system(size: 13, design: .monospaced))
                                            .foregroundStyle(.white)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                }
                                .buttonStyle(.plain)
                                Divider().overlay(Theme.stroke)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Command history")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Players

struct PlayersCard: View {
    @EnvironmentObject private var controller: ServerController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Players", systemImage: "person.2.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("\(controller.players.count) online")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }
            if controller.players.isEmpty {
                Text(controller.runState == .running ? "No players online yet." : "Start the server to see who joins.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                ForEach(controller.players, id: \.self) { player in
                    HStack(spacing: 10) {
                        Text(String(player.prefix(1)).uppercased())
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Theme.accent.opacity(0.35), in: Circle())
                        Text(player)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Spacer()
                        PlayerActionButton(title: "OP", color: Theme.accent) {
                            controller.sendCommand("op \(player)")
                        }
                        PlayerActionButton(title: "Kick", color: Theme.orange) {
                            controller.sendCommand("kick \(player)")
                        }
                        PlayerActionButton(title: "Ban", color: Theme.red) {
                            controller.sendCommand("ban \(player)")
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(14)
        .cardBackground()
    }
}

struct PlayerActionButton: View {
    let title: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(color.opacity(0.14), in: Capsule())
            .buttonStyle(.plain)
    }
}

// MARK: - Cross-play

struct CrossPlayCard: View {
    @EnvironmentObject private var controller: ServerController

    private var toggleBinding: Binding<Bool> {
        Binding(
            get: { controller.crossPlayEnabled },
            set: { newValue in
                Task { await controller.setCrossPlayEnabled(newValue) }
            }
        )
    }

    private var portBinding: Binding<Int> {
        Binding(
            get: { controller.bedrockPort },
            set: { controller.setBedrockPort($0) }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.swap")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.green)
                    .frame(width: 36, height: 36)
                    .background(Theme.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bedrock cross-play")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Geyser + Floodgate bridge")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Toggle("", isOn: toggleBinding)
                    .labelsHidden()
                    .tint(Theme.green)
            }

            if controller.crossPlayWorking {
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.accent)
                    Text(controller.installTitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    if let fraction = controller.installFraction {
                        Text("\(Int(fraction * 100))%")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            } else if controller.crossPlayEnabled {
                HStack {
                    Text("Bedrock port")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Stepper(value: portBinding, in: 1024...65535, step: 1) {
                        Text("\(controller.bedrockPort)")
                            .font(.footnote.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.white)
                    }
                    .fixedSize()
                }
                Text("Bedrock players join the same world on this UDP port. Restart the server after changing it.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text("Let Minecraft Bedrock players join the Java world. Installs the Geyser and Floodgate plugins into the server.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }

            if let error = controller.crossPlayError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Theme.red)
            }
        }
        .padding(14)
        .cardBackground()
    }
}

// MARK: - Version compatibility

struct VersionCompatCard: View {
    @EnvironmentObject private var controller: ServerController

    private var toggleBinding: Binding<Bool> {
        Binding(
            get: { controller.versionCompatEnabled },
            set: { newValue in
                Task { await controller.setVersionCompatEnabled(newValue) }
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.uturn.backward.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.violet)
                    .frame(width: 36, height: 36)
                    .background(Theme.violet.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Join from any version")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("ViaVersion + ViaBackwards")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Toggle("", isOn: toggleBinding)
                    .labelsHidden()
                    .tint(Theme.violet)
            }

            if controller.versionCompatWorking {
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.accent)
                    Text(controller.installTitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    if let fraction = controller.installFraction {
                        Text("\(Int(fraction * 100))%")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
            } else {
                Text(controller.versionCompatEnabled
                     ? "Older and newer Minecraft clients are translated to the server version, so friends on different versions can join the same world. Restart after changing it."
                     : "Turn on to let clients on other Minecraft versions join through ViaVersion + ViaBackwards.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }

            if let error = controller.versionCompatError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Theme.red)
            }
        }
        .padding(14)
        .cardBackground()
    }
}

// MARK: - Console address bar

struct ConsoleAddressBar: View {
    @EnvironmentObject private var controller: ServerController
    @State private var copied = false

    private var javaAddress: String? {
        controller.tunnelAddress ?? controller.localIP.map { "\($0):\(controller.javaPort)" }
    }

    private var live: Bool { controller.tunnelAddress != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle()
                    .fill(live ? Theme.green : Theme.orange)
                    .frame(width: 6, height: 6)
                Text(live ? "JOIN IP:PORT · LIVE" : "JOIN IP:PORT · LOCAL ONLY")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                Spacer()
                if let java = javaAddress {
                    Button {
                        UIPasteboard.general.string = java
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    } label: {
                        Text(copied ? "Copied" : "Copy")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(copied ? Theme.green : Theme.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((copied ? Theme.green : Theme.accent).opacity(0.15), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let java = javaAddress {
                HStack(spacing: 6) {
                    Text("Java")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text(java)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .textSelection(.enabled)
                }
            }
            if let bedrock = controller.bedrockTunnelAddress {
                HStack(spacing: 6) {
                    Text("Bedrock")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text(bedrock)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.green)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .textSelection(.enabled)
                }
            }
            if let web = controller.webTunnelURL {
                HStack(spacing: 6) {
                    Text("Web")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text(web)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardSoft.opacity(0.75), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}

// MARK: - Keep alive

struct KeepAliveCard: View {
    @EnvironmentObject private var controller: ServerController

    private var toggleBinding: Binding<Bool> {
        Binding(
            get: { controller.keepAliveEnabled },
            set: { controller.setKeepAliveEnabled($0) }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.red)
                    .frame(width: 36, height: 36)
                    .background(Theme.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keep server alive")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Auto-restart & resume on return")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Toggle("", isOn: toggleBinding)
                    .labelsHidden()
                    .tint(Theme.green)
            }

            if controller.restartAttempts > 0 {
                HStack(spacing: 6) {
                    ProgressView()
                        .tint(Theme.orange)
                    Text("Restart attempt \(controller.restartAttempts)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.orange)
                }
            }

            Text(controller.keepAliveEnabled
                 ? "If the server exits unexpectedly it restarts by itself after a few seconds, and when you come back to the app it checks the server and starts it again if it stopped. The console keeps its last lines."
                 : "Turn on to restart the server automatically after a crash and resume it when the app comes back.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
        .cardBackground()
    }
}

// MARK: - Quick links

struct QuickLinks: View {
    var body: some View {
        HStack(spacing: 10) {
            QuickLink(title: "Files", subtitle: "Edit server files", icon: "folder.fill", color: Theme.accent) {
                FileBrowserView(directory: AppPaths.serverDirectory)
            }
            QuickLink(title: "Join", subtitle: "IP & QR code", icon: "qrcode", color: Theme.green) {
                JoinView()
            }
            QuickLink(title: "Settings", subtitle: "server.properties", icon: "slider.horizontal.3", color: Theme.violet) {
                SettingsView()
            }
        }
    }
}

struct QuickLink<Destination: View>: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            destination()
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 34, height: 34)
                    .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .cardBackground(cornerRadius: 14)
        }
        .buttonStyle(.plain)
    }
}
