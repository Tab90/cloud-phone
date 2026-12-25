import Foundation
import CryptoKit

enum DownloadError: LocalizedError {
    case badStatus(Int)
    case missingFile
    case checksumMismatch(expected: String, actual: String)

    var errorDescription: String? {
        switch self {
        case .badStatus(let code):
            return "The server answered with HTTP \(code)."
        case .missingFile:
            return "The download finished without a file."
        case .checksumMismatch(let expected, let actual):
            return "The downloaded file did not match its checksum (expected \(expected.prefix(12))…, got \(actual.prefix(12))…)."
        }
    }
}

/// URLSession downloads with progress, plus small JSON/text fetch and SHA-256 helpers.
final class Downloader: NSObject, URLSessionDownloadDelegate {
    static let shared = Downloader()

    private var session: URLSession!
    private var entries: [Int: Entry] = [:]
    private let lock = NSLock()

    private final class Entry {
        let onProgress: (Double) -> Void
        let continuation: CheckedContinuation<URL, Error>
        var movedTo: URL?
        var lastReported: Double = -1

        init(onProgress: @escaping (Double) -> Void, continuation: CheckedContinuation<URL, Error>) {
            self.onProgress = onProgress
            self.continuation = continuation
        }
    }

    private override init() {
        super.init()
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 90
        configuration.timeoutIntervalForResource = 600
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    func download(from url: URL, to destination: URL, onProgress: @escaping (Double) -> Void = { _ in }) async throws {
        let temp = try await downloadToTemp(from: url, onProgress: onProgress)
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        do {
            try fm.moveItem(at: temp, to: destination)
        } catch {
            try fm.copyItem(at: temp, to: destination)
            try? fm.removeItem(at: temp)
        }
    }

    private func downloadToTemp(from url: URL, onProgress: @escaping (Double) -> Void) async throws -> URL {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.downloadTask(with: url)
            let id = task.taskIdentifier
            lock.lock()
            entries[id] = Entry(onProgress: onProgress, continuation: continuation)
            lock.unlock()
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(1, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite))
        lock.lock()
        guard let entry = entries[downloadTask.taskIdentifier] else {
            lock.unlock()
            return
        }
        guard fraction - entry.lastReported >= 0.01 || fraction >= 1 else {
            lock.unlock()
            return
        }
        entry.lastReported = fraction
        let callback = entry.onProgress
        lock.unlock()
        callback(fraction)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let fm = FileManager.default
        let moved = fm.temporaryDirectory.appendingPathComponent("dl-\(UUID().uuidString)")
        do {
            try fm.moveItem(at: location, to: moved)
        } catch {
            try? fm.copyItem(at: location, to: moved)
        }
        lock.lock()
        if fm.fileExists(atPath: moved.path) {
            entries[downloadTask.taskIdentifier]?.movedTo = moved
        }
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let entry = entries.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        guard let entry else { return }
        if let error {
            if let moved = entry.movedTo { try? FileManager.default.removeItem(at: moved) }
            entry.continuation.resume(throwing: error)
            return
        }
        if let http = task.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            if let moved = entry.movedTo { try? FileManager.default.removeItem(at: moved) }
            entry.continuation.resume(throwing: DownloadError.badStatus(http.statusCode))
            return
        }
        guard let file = entry.movedTo else {
            entry.continuation.resume(throwing: DownloadError.missingFile)
            return
        }
        entry.continuation.resume(returning: file)
    }

    // MARK: - Simple fetches

    static func fetchData(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DownloadError.badStatus(http.statusCode)
        }
        return data
    }

    static func fetchText(_ url: URL) async throws -> String {
        String(decoding: try await fetchData(url), as: UTF8.self)
    }

    static func sha256Hex(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
