import Foundation
import Combine
import Darwin

/// Live readings of the machine the cloud phone runs on: RAM, CPU, storage and
/// network, plus the Minecraft server process itself (RSS and CPU via `ps`).
@MainActor
final class SystemMonitor: ObservableObject {
    @Published private(set) var ramTotal: UInt64 = ProcessInfo.processInfo.physicalMemory
    @Published private(set) var ramUsed: UInt64 = 0
    @Published private(set) var cpuUsage: Double = 0
    @Published private(set) var cpuCores: Int = ProcessInfo.processInfo.processorCount
    @Published private(set) var storageTotal: Int64 = 0
    @Published private(set) var storageFree: Int64 = 0
    @Published private(set) var appDataSize: Int64 = 0
    @Published private(set) var networkDownRate: Double = 0
    @Published private(set) var networkUpRate: Double = 0
    @Published private(set) var serverRSS: UInt64 = 0
    @Published private(set) var serverCPU: Double = 0

    @Published private(set) var ramHistory: [Double] = []
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var serverRssHistory: [Double] = []
    @Published private(set) var serverCpuHistory: [Double] = []
    @Published private(set) var downHistory: [Double] = []
    @Published private(set) var upHistory: [Double] = []

    var serverPid: pid_t? {
        didSet {
            if serverPid != oldValue {
                serverRSS = 0
                serverCPU = 0
            }
        }
    }

    private let historyLimit = 60
    private var timer: Timer?
    private var lastCPUTicks: (user: UInt32, system: UInt32, idle: UInt32, nice: UInt32)?
    private var lastInterfaceCounters: [String: (rx: UInt32, tx: UInt32)] = [:]
    private var lastSampleDate: Date?
    private var lastServerProbe: Date = .distantPast
    private var lastStorageProbe: Date = .distantPast
    private var probingServer = false
    private var storageProbeInFlight = false

    func start() {
        guard timer == nil else { return }
        sample()
        let newTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sample()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Sampling

    private func sample() {
        let now = Date()
        let elapsed = max(now.timeIntervalSince(lastSampleDate ?? now), 0.1)
        lastSampleDate = now

        sampleMemory()
        sampleCPU()
        sampleNetwork(elapsed: elapsed)

        if now.timeIntervalSince(lastStorageProbe) > 8 {
            lastStorageProbe = now
            probeStorage()
        }
        if let pid = serverPid {
            if now.timeIntervalSince(lastServerProbe) > 2 {
                lastServerProbe = now
                probeServer(pid: pid)
            }
        } else if serverRSS != 0 || serverCPU != 0 {
            serverRSS = 0
            serverCPU = 0
        }

        pushHistory()
    }

    private func sampleMemory() {
        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let page = UInt64(pageSize == 0 ? 16384 : pageSize)

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                host_statistics64(mach_host_self(), host_flavor_t(HOST_VM_INFO64), intPointer, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }
        let usedPages = UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        ramUsed = min(usedPages &* page, ProcessInfo.processInfo.physicalMemory)
        ramTotal = ProcessInfo.processInfo.physicalMemory
    }

    private func sampleCPU() {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer -> kern_return_t in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPointer in
                host_statistics(mach_host_self(), host_flavor_t(HOST_CPU_LOAD_INFO), intPointer, &count)
            }
        }
        guard result == KERN_SUCCESS else { return }

        var ticks = [UInt32](repeating: 0, count: 4)
        withUnsafePointer(to: info.cpu_ticks) { pointer in
            pointer.withMemoryRebound(to: UInt32.self, capacity: 4) { buffer in
                for index in 0..<4 {
                    ticks[index] = buffer[index]
                }
            }
        }
        let user = ticks[0]
        let system = ticks[1]
        let idle = ticks[2]
        let nice = ticks[3]
        defer { lastCPUTicks = (user, system, idle, nice) }
        guard let previous = lastCPUTicks else { return }

        func delta(_ current: UInt32, _ old: UInt32) -> Double {
            Double(current &- old)
        }
        let dUser = delta(user, previous.user)
        let dSystem = delta(system, previous.system)
        let dIdle = delta(idle, previous.idle)
        let dNice = delta(nice, previous.nice)
        let total = dUser + dSystem + dIdle + dNice
        guard total > 0 else { return }
        cpuUsage = min(1, max(0, (dUser + dSystem + dNice) / total))
    }

    private func sampleNetwork(elapsed: Double) {
        var addressList: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addressList) == 0, let first = addressList else { return }
        defer { freeifaddrs(addressList) }

        var downDelta: UInt64 = 0
        var upDelta: UInt64 = 0
        var current: [String: (rx: UInt32, tx: UInt32)] = [:]

        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = pointer {
            defer { pointer = entry.pointee.ifa_next }
            guard let addr = entry.pointee.ifa_addr else { continue }
            guard Int32(addr.pointee.sa_family) == AF_LINK else { continue }
            guard let dataPointer = entry.pointee.ifa_data else { continue }
            let name = String(cString: entry.pointee.ifa_name)
            let data = dataPointer.assumingMemoryBound(to: if_data.self).pointee
            let rx = data.ifi_ibytes
            let tx = data.ifi_obytes
            current[name] = (rx, tx)
            if let previous = lastInterfaceCounters[name] {
                downDelta += UInt64(rx &- previous.rx)
                upDelta += UInt64(tx &- previous.tx)
            }
        }
        lastInterfaceCounters = current
        networkDownRate = Double(downDelta) / elapsed
        networkUpRate = Double(upDelta) / elapsed
    }

    private func probeStorage() {
        if storageProbeInFlight { return }
        storageProbeInFlight = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let fm = FileManager.default
            var total: Int64 = 0
            var free: Int64 = 0
            if let values = try? AppPaths.supportDirectory.resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey
            ]) {
                total = Int64(values.volumeTotalCapacity ?? 0)
                if let important = values.volumeAvailableCapacityForImportantUsage {
                    free = Int64(important)
                } else if let available = values.volumeAvailableCapacity {
                    free = Int64(available)
                }
            }
            var size: Int64 = 0
            if let enumerator = fm.enumerator(at: AppPaths.supportDirectory, includingPropertiesForKeys: [.fileSizeKey], options: []) {
                for case let url as URL in enumerator {
                    if let values = try? url.resourceValues(forKeys: [.fileSizeKey]), let fileSize = values.fileSize {
                        size += Int64(fileSize)
                    }
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.storageTotal = total
                self.storageFree = free
                self.appDataSize = size
                self.storageProbeInFlight = false
            }
        }
    }

    private func probeServer(pid: pid_t) {
        if probingServer { return }
        probingServer = true
        let child = ChildProcess()
        var output = Data()
        child.onOutput = { data in
            output.append(data)
        }
        child.onExit = { [weak self] _ in
            let text = String(decoding: output, as: UTF8.self)
            let parts = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).compactMap { Double($0) }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.probingServer = false
                if parts.count >= 2 {
                    self.serverRSS = UInt64(max(0, parts[0]) * 1024)
                    self.serverCPU = max(0, parts[1]) / 100.0
                } else {
                    self.serverRSS = 0
                    self.serverCPU = 0
                }
            }
        }
        do {
            try child.run(
                executable: URL(fileURLWithPath: "/bin/ps"),
                arguments: ["-o", "rss=,pcpu=", "-p", "\(pid)"],
                workingDirectory: AppPaths.supportDirectory
            )
        } catch {
            probingServer = false
        }
    }

    // MARK: - History

    private func pushHistory() {
        let heapMax = 1536.0 * 1_048_576.0
        push(ramTotal > 0 ? Double(ramUsed) / Double(ramTotal) : 0, keyPath: \.ramHistory)
        push(cpuUsage, keyPath: \.cpuHistory)
        push(Double(serverRSS) / heapMax, keyPath: \.serverRssHistory)
        push(min(1, serverCPU), keyPath: \.serverCpuHistory)
        push(networkDownRate, keyPath: \.downHistory)
        push(networkUpRate, keyPath: \.upHistory)
    }

    private func push(_ value: Double, keyPath: ReferenceWritableKeyPath<SystemMonitor, [Double]>) {
        var series = self[keyPath: keyPath]
        series.append(value)
        if series.count > historyLimit {
            series.removeFirst(series.count - historyLimit)
        }
        self[keyPath: keyPath] = series
    }
}
