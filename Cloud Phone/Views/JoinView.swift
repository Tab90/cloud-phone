import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

struct JoinView: View {
    @EnvironmentObject private var controller: ServerController
    @State private var copied: String?

    private var javaLocalAddress: String {
        "\(controller.localIP ?? "127.0.0.1"):\(controller.javaPort)"
    }

    private var publicJavaAddress: String? {
        guard let ip = controller.publicIP else { return nil }
        return "\(ip):\(controller.javaPort)"
    }

    private var javaShareAddress: String {
        controller.tunnelAddress ?? publicJavaAddress ?? javaLocalAddress
    }

    private var bedrockLocalAddress: String {
        "\(controller.localIP ?? "127.0.0.1"):\(controller.bedrockPort)"
    }

    private var bedrockPublicAddress: String? {
        if let mapped = controller.bedrockMappedAddress { return mapped }
        guard let ip = controller.publicIP else { return nil }
        return "\(ip):\(controller.bedrockPort)"
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 14) {
                    tunnelCard
                    webCard
                    javaCard
                    if controller.crossPlayEnabled {
                        bedrockCard
                    }
                    reachabilityCard
                    Text("The server runs on the cloud phone — an iOS Simulator hosted on a cloud Mac behind NAT. The public tunnel above is the way in from the internet; the local address only works on the same network.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
            }
        }
        .navigationTitle("Join")
        .navigationBarTitleDisplayMode(.inline)
        .task { await controller.refreshNetwork() }
    }

    // MARK: - Tunnel

    private var tunnelCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "globe.americas.fill")
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Public tunnel")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Joinable from outside the cloud network")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { controller.tunnelEnabled },
                    set: { newValue in Task { await controller.setTunnelEnabled(newValue) } }
                ))
                .labelsHidden()
                .tint(Theme.green)
            }

            if controller.tunnelWorking {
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
            } else if let address = controller.tunnelAddress {
                AddressRow(label: "Use this address from anywhere", value: address, copied: $copied)
                Text("Free Pinggy sessions last about an hour; the app reopens the tunnel automatically when it expires or drops.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                Text(tunnelIdleText)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }

            if let error = controller.tunnelError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Theme.red)
            }
        }
        .padding(14)
        .cardBackground()
    }

    private var tunnelIdleText: String {
        if !controller.tunnelEnabled {
            return "Turn the tunnel on to give the server a public pinggy-free.link address. Without it, NAT makes Minecraft show the server as offline from outside."
        }
        if controller.runState == .stopped {
            return "The tunnel opens automatically when the server starts."
        }
        return "Opening tunnel…"
    }

    // MARK: - Web dashboard

    private var webCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "macwindow")
                    .foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Web dashboard")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text("Same dashboard in any browser")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
            }
            if let url = controller.webTunnelURL {
                AddressRow(label: "Dashboard link", value: url, copied: $copied)
                Text("Start/stop, console, commands, players, files, settings and performance — all from Safari or any browser.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            } else if controller.webTunnelWorking {
                HStack(spacing: 8) {
                    ProgressView().tint(Theme.accent)
                    Text("Opening web dashboard tunnel…")
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            } else if let error = controller.webTunnelError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Theme.red)
            } else {
                Text("Starting the web dashboard…")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(14)
        .cardBackground()
    }

    // MARK: - Java

    private var javaCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "desktopcomputer")
                    .foregroundStyle(Theme.accent)
                Text("Java Edition")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("Port \(controller.javaPort)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }

            if let tunnel = controller.tunnelAddress {
                AddressRow(label: "Tunnel address", value: tunnel, copied: $copied)
            }
            AddressRow(label: "Local address (same network)", value: javaLocalAddress, copied: $copied)
            if let publicAddress = publicJavaAddress {
                AddressRow(label: "Public IP (may be blocked by NAT)", value: publicAddress, copied: $copied)
            }

            if let qr = QRCode.image(for: javaShareAddress) {
                VStack(spacing: 8) {
                    QRCodeCard(image: qr)
                    Text(javaShareAddress)
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.textSecondary)
                }
                .frame(maxWidth: .infinity)
            }

            Text("Minecraft Java Edition → Multiplayer → Add Server, then paste the tunnel address.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
        .cardBackground()
    }

    // MARK: - Bedrock

    private var bedrockCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "ipad.and.iphone")
                    .foregroundStyle(Theme.green)
                Text("Bedrock Edition")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Text("UDP \(controller.bedrockPort)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }

            if let bedrockTunnel = controller.bedrockTunnelAddress {
                AddressRow(label: "Bedrock tunnel address (join from anywhere)", value: bedrockTunnel, copied: $copied)
            } else if let mapped = controller.bedrockMappedAddress {
                AddressRow(label: "NAT-mapped address (found by Geyser)", value: mapped, copied: $copied)
            }
            AddressRow(label: "Local address (same network)", value: bedrockLocalAddress, copied: $copied)
            if let publicAddress = bedrockPublicAddress {
                AddressRow(label: "Public IP + port (may be blocked)", value: publicAddress, copied: $copied)
            }
            if let error = controller.bedrockTunnelError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Theme.red)
            }

            Text("Minecraft Bedrock → Play → Servers → Add Server, using the tunnel address (host and port). Cross-play runs through Geyser + Floodgate.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(14)
        .cardBackground()
    }

    // MARK: - Reachability

    private var reachabilityCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Reachability", systemImage: "network")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    Task { await controller.checkReachability() }
                } label: {
                    if controller.reachability == .checking {
                        ProgressView().tint(Theme.accent)
                    } else {
                        Text("Check")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }
                .buttonStyle(.plain)
                .disabled(controller.reachability == .checking)
            }

            Text(reachabilityText)
                .font(.footnote)
                .foregroundStyle(reachabilityColor)

            if controller.runState != .running && controller.reachability != .reachable {
                Text("Start the server first — a stopped server never answers.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(14)
        .cardBackground()
    }

    private var reachabilityText: String {
        if controller.tunnelAddress != nil && controller.reachability == .unknown {
            return "The public tunnel is online. Tap Check to test the cloud phone's own public IP, or simply use the tunnel address above."
        }
        let address = "\(controller.publicIP ?? "public IP"):\(controller.javaPort)"
        switch controller.reachability {
        case .unknown:
            return "Tap Check to see whether \(address) answers from the internet."
        case .checking:
            return "Checking \(address)…"
        case .reachable:
            return "The port answered — \(address) is reachable from the internet."
        case .unreachable:
            if controller.publicIP == nil {
                return "No public IP could be detected."
            }
            return "Nothing answered on \(address) — the cloud phone is behind NAT. Use the public tunnel address instead."
        }
    }

    private var reachabilityColor: Color {
        switch controller.reachability {
        case .unknown, .checking: return Theme.textSecondary
        case .reachable: return Theme.green
        case .unreachable: return Theme.orange
        }
    }
}

struct AddressRow: View {
    let label: String
    let value: String
    @Binding var copied: String?
    var copyable: Bool = true

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                Text(value)
                    .font(.subheadline.weight(.semibold).monospaced())
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
            }
            Spacer()
            if copyable {
                Button {
                    UIPasteboard.general.string = value
                    copied = value
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if copied == value { copied = nil }
                    }
                } label: {
                    Text(copied == value ? "Copied" : "Copy")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(copied == value ? Theme.green : Theme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            (copied == value ? Theme.green : Theme.accent).opacity(0.14),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(Theme.cardSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct QRCodeCard: View {
    let image: UIImage

    var body: some View {
        Image(uiImage: image)
            .interpolation(.none)
            .resizable()
            .scaledToFit()
            .frame(width: 168, height: 168)
            .padding(10)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

enum QRCode {
    static func image(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext()
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
