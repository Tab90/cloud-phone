import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var controller: ServerController

    @State private var draft = ServerSettings(properties: .defaultProperties)
    @State private var portText = "25565"
    @State private var loaded = false
    @State private var validationError: String?
    @State private var savedFlash: String?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    section("General") {
                        FieldRow(title: "Server name (MOTD)") {
                            TextField("Minecraft server", text: $draft.motd)
                                .multilineTextAlignment(.trailing)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Divider().overlay(Theme.stroke)
                        PickerRow(title: "Difficulty") {
                            Picker("Difficulty", selection: $draft.difficulty) {
                                ForEach(ServerSettings.difficultyOptions, id: \.self) { option in
                                    Text(option.capitalized).tag(option)
                                }
                            }
                            .labelsHidden()
                            .tint(Theme.accent)
                        }
                        Divider().overlay(Theme.stroke)
                        PickerRow(title: "Game mode") {
                            Picker("Game mode", selection: $draft.gamemode) {
                                ForEach(ServerSettings.gamemodeOptions, id: \.self) { option in
                                    Text(option.capitalized).tag(option)
                                }
                            }
                            .labelsHidden()
                            .tint(Theme.accent)
                        }
                    }

                    section("Players") {
                        HStack {
                            Text("Max players")
                                .font(.subheadline)
                                .foregroundStyle(.white)
                            Spacer()
                            Stepper(value: $draft.maxPlayers, in: 1...200, step: 1) {
                                Text("\(draft.maxPlayers)")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(.white)
                            }
                            .fixedSize()
                        }
                        Divider().overlay(Theme.stroke)
                        Toggle("PvP", isOn: $draft.pvp)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .tint(Theme.green)
                        Divider().overlay(Theme.stroke)
                        Toggle("White-list", isOn: $draft.whiteList)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .tint(Theme.green)
                        Divider().overlay(Theme.stroke)
                        Toggle("Online mode", isOn: $draft.onlineMode)
                            .font(.subheadline)
                            .foregroundStyle(.white)
                            .tint(Theme.green)
                        Text("Online mode verifies players against Mojang accounts. Off is easiest for a quick server friends can join.")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }

                    section("World") {
                        HStack {
                            Text("View distance")
                                .font(.subheadline)
                                .foregroundStyle(.white)
                            Spacer()
                            Text("\(draft.viewDistance) chunks")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Theme.textSecondary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(draft.viewDistance) },
                                set: { draft.viewDistance = Int($0.rounded()) }
                            ),
                            in: 3...20,
                            step: 1
                        )
                        .tint(Theme.accent)
                        Divider().overlay(Theme.stroke)
                        FieldRow(title: "Seed") {
                            TextField("Random", text: $draft.seed)
                                .multilineTextAlignment(.trailing)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                    }

                    section("Network") {
                        FieldRow(title: "Server port") {
                            TextField("25565", text: $portText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                        }
                        Text("Saving writes these values into server.properties. A running server needs a restart before it picks them up.")
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                    }

                    Button {
                        save()
                    } label: {
                        Text("Save settings")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
                }
                .padding(14)
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard !loaded else { return }
            draft = controller.settings
            portText = String(controller.settings.port)
            loaded = true
        }
        .alert(
            "Check your settings",
            isPresented: Binding(
                get: { validationError != nil },
                set: { if !$0 { validationError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(validationError ?? "")
        }
        .overlay(alignment: .top) {
            if let savedFlash {
                Text(savedFlash)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.green.opacity(0.92), in: Capsule())
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
            }
        }
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.caption2.weight(.bold))
                .foregroundStyle(Theme.textSecondary)
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .padding(14)
            .cardBackground()
        }
    }

    private func save() {
        guard let port = Int(portText.trimmingCharacters(in: .whitespaces)), (1024...65535).contains(port) else {
            validationError = "Server port must be a number between 1024 and 65535."
            return
        }
        var newSettings = draft
        newSettings.port = port
        controller.saveSettings(newSettings)
        draft = newSettings
        portText = String(port)
        let running = controller.runState != .stopped
        savedFlash = running ? "Saved — restart the server to apply" : "Saved to server.properties"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            savedFlash = nil
        }
    }
}

struct FieldRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.white)
            Spacer(minLength: 12)
            content()
                .font(.subheadline)
                .foregroundStyle(.white)
                .tint(Theme.accent)
        }
    }
}

struct PickerRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(.white)
            Spacer()
            content()
        }
    }
}
