import Foundation
import Network
import Darwin

enum NetworkInfo {
    enum Reachability: Equatable {
        case unknown, checking, reachable, unreachable
    }

    /// The LAN IPv4 address of the Mac the simulator runs on.
    static func localIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var candidates: [(name: String, ip: String)] = []
        var pointer: UnsafeMutablePointer<ifaddrs>? = first
        while let current = pointer {
            defer { pointer = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING)
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp, !isLoopback, let addr = current.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: current.pointee.ifa_name)
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: hostname)
                if !ip.hasPrefix("169.254") { candidates.append((name, ip)) }
            }
        }
        if let en0 = candidates.first(where: { $0.name == "en0" }) { return en0.ip }
        return candidates.first?.ip
    }

    static func publicIPv4() async -> String? {
        guard let url = URL(string: "https://api.ipify.org") else { return nil }
        if let text = try? await Downloader.fetchText(url) {
            let ip = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if isValidIPv4(ip) { return ip }
        }
        return nil
    }

    static func isValidIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let number = Int(part), number >= 0, number <= 255 else { return false }
            return String(number) == String(part)
        }
    }

    /// Opens a TCP connection and reports whether the port answered.
    static func checkTCP(host: String, port: UInt16, timeout: TimeInterval = 5) async -> Bool {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return false }
        final class Flag {
            var done = false
            let lock = NSLock()
            func claim() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if done { return false }
                done = true
                return true
            }
        }
        return await withCheckedContinuation { continuation in
            let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
            let flag = Flag()
            let finish: (Bool) -> Void = { result in
                if flag.claim() {
                    connection.cancel()
                    continuation.resume(returning: result)
                }
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .cancelled: finish(false)
                case .waiting: finish(false)
                default: break
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { finish(false) }
            connection.start(queue: .global(qos: .utility))
        }
    }
}
