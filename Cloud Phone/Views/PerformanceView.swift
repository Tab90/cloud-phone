import SwiftUI

struct PerformanceCard: View {
    @EnvironmentObject private var monitor: SystemMonitor

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]
    private let heapMaxBytes = 1536.0 * 1_048_576.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Performance", systemImage: "waveform.path.ecg")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                HStack(spacing: 5) {
                    Circle()
                        .fill(Theme.green)
                        .frame(width: 6, height: 6)
                    Text("live · cloud phone")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            LazyVGrid(columns: columns, spacing: 10) {
                MetricTile(
                    title: "CPU",
                    value: percent(monitor.cpuUsage),
                    subtitle: "\(monitor.cpuCores) cores · host Mac",
                    tint: Theme.accent
                ) {
                    SparklineView(values: monitor.cpuHistory, scaleMax: 1.0, color: Theme.accent)
                }
                MetricTile(
                    title: "Server CPU",
                    value: percent(monitor.serverCPU),
                    subtitle: monitor.serverPid == nil ? "server not running" : "Minecraft process",
                    tint: Theme.cyan
                ) {
                    SparklineView(values: monitor.serverCpuHistory, scaleMax: 1.0, color: Theme.cyan)
                }
                MetricTile(
                    title: "RAM",
                    value: "\(bytes(monitor.ramUsed)) / \(bytes(monitor.ramTotal))",
                    subtitle: "\(bytes(monitor.ramUsed > monitor.ramTotal ? 0 : monitor.ramTotal - monitor.ramUsed)) free · host Mac",
                    tint: Theme.violet
                ) {
                    SparklineView(values: monitor.ramHistory, scaleMax: 1.0, color: Theme.violet)
                }
                MetricTile(
                    title: "Server RAM",
                    value: bytes(monitor.serverRSS),
                    subtitle: "max heap \(bytes(UInt64(heapMaxBytes)))",
                    tint: Theme.green
                ) {
                    SparklineView(values: monitor.serverRssHistory, scaleMax: 1.0, color: Theme.green)
                }
            }

            storagePanel
            networkPanel
        }
        .padding(14)
        .cardBackground()
    }

    private var storagePanel: some View {
        let total = max(0, monitor.storageTotal)
        let free = max(0, monitor.storageFree)
        let used = max(0, total - free)
        let fraction = total > 0 ? Double(used) / Double(total) : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Storage")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.orange)
                Spacer()
                Text("\(bytes(UInt64(free))) free of \(bytes(UInt64(total)))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.textSecondary)
            }
            Text("\(bytes(UInt64(used))) used · server app data \(bytes(UInt64(max(0, monitor.appDataSize))))")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.card)
                    Capsule()
                        .fill(Theme.orange)
                        .frame(width: max(4, geometry.size.width * min(max(fraction, 0), 1)))
                }
            }
            .frame(height: 8)
            Text("\(Int((fraction * 100).rounded()))% of the Mac's disk is in use")
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(12)
        .background(Theme.console.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var networkPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Network")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.green)
                Spacer()
                Text("host Mac traffic")
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary.opacity(0.8))
            }
            HStack(spacing: 16) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.green)
                    Text(rate(monitor.networkDownRate))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.orange)
                    Text(rate(monitor.networkUpRate))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                Spacer()
            }
            SparklineView(
                values: monitor.downHistory,
                scaleMax: nil,
                color: Theme.green,
                secondary: monitor.upHistory,
                secondaryColor: Theme.orange
            )
            .frame(height: 38)
        }
        .padding(12)
        .background(Theme.console.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func percent(_ value: Double) -> String {
        "\(Int((min(max(value, 0), 1) * 100).rounded()))%"
    }

    private func bytes(_ value: UInt64) -> String {
        let double = Double(value)
        if double >= 1_073_741_824 { return String(format: "%.1f GB", double / 1_073_741_824) }
        if double >= 1_048_576 { return String(format: "%.0f MB", double / 1_048_576) }
        if double >= 1024 { return String(format: "%.0f KB", double / 1024) }
        return "\(value) B"
    }

    private func rate(_ bytesPerSecond: Double) -> String {
        if bytesPerSecond >= 1_048_576 { return String(format: "%.1f MB/s", bytesPerSecond / 1_048_576) }
        if bytesPerSecond >= 1024 { return String(format: "%.0f KB/s", bytesPerSecond / 1024) }
        return String(format: "%.0f B/s", bytesPerSecond)
    }
}

struct MetricTile<Graph: View>: View {
    let title: String
    let value: String
    let subtitle: String
    let tint: Color
    @ViewBuilder let graph: () -> Graph

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            graph()
                .frame(height: 34)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(Theme.console.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct SparklineView: View {
    let values: [Double]
    var scaleMax: Double?
    let color: Color
    var secondary: [Double]?
    var secondaryColor: Color = Theme.cyan

    var body: some View {
        Canvas { context, size in
            let dataMax = max(values.max() ?? 0, secondary?.max() ?? 0)
            let top = scaleMax ?? max(dataMax * 1.15, 1024)
            guard top > 0 else { return }

            context.stroke(
                Path(CGRect(x: 0, y: size.height - 0.5, width: size.width, height: 0)),
                with: .color(Color.white.opacity(0.06)),
                lineWidth: 1
            )

            if let secondary, secondary.count > 1 {
                context.stroke(line(for: secondary, top: top, size: size),
                               with: .color(secondaryColor.opacity(0.9)),
                               style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
            if values.count > 1 {
                context.stroke(line(for: values, top: top, size: size),
                               with: .color(color),
                               style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private func line(for series: [Double], top: Double, size: CGSize) -> Path {
        var path = Path()
        let step = size.width / CGFloat(max(series.count - 1, 1))
        for (index, value) in series.enumerated() {
            let x = CGFloat(index) * step
            let normalized = CGFloat(min(max(value / top, 0), 1))
            let y = size.height - normalized * (size.height - 2) - 1
            if index == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}
