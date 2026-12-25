import Foundation
import Compression

enum ArchiveError: LocalizedError {
    case notGzip
    case inflateFailed
    case corruptArchive
    case unsafePath(String)

    var errorDescription: String? {
        switch self {
        case .notGzip:
            return "The downloaded runtime is not a valid gzip archive."
        case .inflateFailed:
            return "Could not decompress the Java runtime archive."
        case .corruptArchive:
            return "The archive is damaged."
        case .unsafePath(let path):
            return "Unexpected path inside the archive: \(path)"
        }
    }
}

/// Pure-Swift `.tar.gz` extraction (gzip via Compression framework, tar parsed by hand).
/// No external tools are needed, so it works inside the simulator sandbox.
enum ArchiveExtractor {
    static func extractTarGz(at archive: URL, to destination: URL) throws {
        let fm = FileManager.default
        let tarURL = fm.temporaryDirectory.appendingPathComponent("archive-\(UUID().uuidString).tar")
        defer { try? fm.removeItem(at: tarURL) }
        try gunzip(archive, to: tarURL)
        try untar(tarURL, to: destination)
    }

    // MARK: - gzip

    private static func gunzip(_ source: URL, to destination: URL) throws {
        let fm = FileManager.default
        try? fm.removeItem(at: destination)
        _ = fm.createFile(atPath: destination.path, contents: nil)
        let input = try FileHandle(forReadingFrom: source)
        let output = try FileHandle(forWritingTo: destination)
        defer {
            try? input.close()
            try? output.close()
        }

        guard let headerData = try input.read(upToCount: 10), headerData.count == 10 else { throw ArchiveError.notGzip }
        let header = [UInt8](headerData)
        guard header[0] == 0x1F, header[1] == 0x8B, header[2] == 0x08 else { throw ArchiveError.notGzip }
        let flags = header[3]

        if flags & 0x04 != 0 {
            guard let lenData = try input.read(upToCount: 2), lenData.count == 2 else { throw ArchiveError.notGzip }
            let bytes = [UInt8](lenData)
            let extraLength = Int(bytes[0]) | (Int(bytes[1]) << 8)
            _ = try input.read(upToCount: extraLength)
        }
        if flags & 0x08 != 0 { try skipZeroTerminated(input) }
        if flags & 0x10 != 0 { try skipZeroTerminated(input) }
        if flags & 0x02 != 0 { _ = try input.read(upToCount: 2) }

        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw ArchiveError.inflateFailed
        }
        defer { compression_stream_destroy(stream) }

        let bufferSize = 256 * 1024
        let dstBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        let srcBuffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer {
            dstBuffer.deallocate()
            srcBuffer.deallocate()
        }

        var finished = false
        while !finished {
            let chunk = try input.read(upToCount: bufferSize) ?? Data()
            if chunk.isEmpty {
                // Flush whatever is left in the inflater.
                while true {
                    stream.pointee.src_ptr = UnsafePointer(srcBuffer)
                    stream.pointee.src_size = 0
                    stream.pointee.dst_ptr = dstBuffer
                    stream.pointee.dst_size = bufferSize
                    let status = compression_stream_process(stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                    let produced = bufferSize - stream.pointee.dst_size
                    if produced > 0 {
                        try output.write(contentsOf: Data(bytes: dstBuffer, count: produced))
                    }
                    if status == COMPRESSION_STATUS_OK && produced > 0 { continue }
                    break
                }
                break
            }

            var reachedEnd = false
            var failed = false
            var writeError: Error?
            chunk.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
                srcBuffer.update(from: base, count: raw.count)
                stream.pointee.src_ptr = UnsafePointer(srcBuffer)
                stream.pointee.src_size = raw.count
                while true {
                    let before = stream.pointee.src_size
                    stream.pointee.dst_ptr = dstBuffer
                    stream.pointee.dst_size = bufferSize
                    let status = compression_stream_process(stream, 0)
                    let produced = bufferSize - stream.pointee.dst_size
                    if produced > 0 {
                        do {
                            try output.write(contentsOf: Data(bytes: dstBuffer, count: produced))
                        } catch {
                            writeError = error
                            break
                        }
                    }
                    if status == COMPRESSION_STATUS_END {
                        reachedEnd = true
                        break
                    }
                    if status == COMPRESSION_STATUS_ERROR {
                        failed = true
                        break
                    }
                    if stream.pointee.src_size == 0 { break }
                    if produced == 0 && stream.pointee.src_size == before { break }
                }
            }
            if let writeError { throw writeError }
            if failed { throw ArchiveError.inflateFailed }
            if reachedEnd { finished = true }
        }
    }

    private static func skipZeroTerminated(_ handle: FileHandle) throws {
        while true {
            guard let byte = try handle.read(upToCount: 1), let value = byte.first else {
                throw ArchiveError.notGzip
            }
            if value == 0 { return }
        }
    }

    // MARK: - tar

    private static func untar(_ archive: URL, to destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)
        let handle = try FileHandle(forReadingFrom: archive)
        defer { try? handle.close() }

        var paxPath: String?
        var paxLink: String?
        var gnuName: String?
        var gnuLink: String?
        var globalPax: [String: String] = [:]

        while true {
            guard let headerData = try readExactly(handle, 512), headerData.count == 512 else { break }
            let h = [UInt8](headerData)
            if h.allSatisfy({ $0 == 0 }) { break }

            let rawName = field(h, 0, 100)
            let prefix = field(h, 345, 155)
            var name = prefix.isEmpty ? rawName : "\(prefix)/\(rawName)"
            var link = field(h, 157, 100)
            let mode = parseOctal(h, 100, 8)
            let size = parseOctal(h, 124, 12)
            let type = h[156]
            guard size >= 0, size <= 512 * 1024 * 1024 else { throw ArchiveError.corruptArchive }
            let paddedSize = ((size + 511) / 512) * 512
            let pad = paddedSize - size

            let metaTypes: [UInt8] = [UInt8(ascii: "x"), UInt8(ascii: "g"), UInt8(ascii: "L"), UInt8(ascii: "K")]
            if metaTypes.contains(type) {
                let content = try readExactly(handle, size) ?? Data()
                if pad > 0 { _ = try readExactly(handle, pad) }
                if type == UInt8(ascii: "x") {
                    let fields = parsePax(content)
                    paxPath = fields["path"]
                    paxLink = fields["linkpath"]
                } else if type == UInt8(ascii: "g") {
                    for (key, value) in parsePax(content) { globalPax[key] = value }
                } else if type == UInt8(ascii: "L") {
                    gnuName = trimNul(String(decoding: content, as: UTF8.self))
                } else {
                    gnuLink = trimNul(String(decoding: content, as: UTF8.self))
                }
                continue
            }

            if let value = paxPath ?? gnuName ?? globalPax["path"] { name = value }
            if let value = paxLink ?? gnuLink ?? globalPax["linkpath"] { link = value }
            paxPath = nil
            paxLink = nil
            gnuName = nil
            gnuLink = nil

            let hadTrailingSlash = name.hasSuffix("/")
            var relative = name
            while relative.hasPrefix("./") { relative.removeFirst(2) }
            if relative.hasSuffix("/") { relative.removeLast() }
            if relative.isEmpty {
                if size > 0 { _ = try readExactly(handle, paddedSize) }
                continue
            }
            let components = relative.split(separator: "/")
            guard !relative.hasPrefix("/"), !components.contains("..") else {
                throw ArchiveError.unsafePath(name)
            }

            let url = destination.appendingPathComponent(relative)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)

            if type == UInt8(ascii: "5") || hadTrailingSlash {
                var isDirectory: ObjCBool = false
                if fm.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue {
                    try fm.removeItem(at: url)
                }
                try fm.createDirectory(at: url, withIntermediateDirectories: true)
                if size > 0 { _ = try readExactly(handle, paddedSize) }
            } else if type == UInt8(ascii: "2") {
                try? fm.removeItem(at: url)
                try fm.createSymbolicLink(atPath: url.path, withDestinationPath: link)
                if size > 0 { _ = try readExactly(handle, paddedSize) }
            } else if type == UInt8(ascii: "1") {
                // Hard link: copy the already-extracted target.
                if size > 0 { _ = try readExactly(handle, paddedSize) }
                var target = link
                while target.hasPrefix("./") { target.removeFirst(2) }
                let targetURL = destination.appendingPathComponent(target)
                if let data = try? Data(contentsOf: targetURL) {
                    try? fm.removeItem(at: url)
                    _ = fm.createFile(atPath: url.path, contents: data)
                    try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: url.path)
                }
            } else if type == UInt8(ascii: "0") || type == UInt8(ascii: "7") || type == 0 {
                let content = try readExactly(handle, size) ?? Data()
                if pad > 0 { _ = try readExactly(handle, pad) }
                try? fm.removeItem(at: url)
                _ = fm.createFile(atPath: url.path, contents: content)
                let permissions = (mode & 0o777) == 0 ? 0o644 : (mode & 0o777)
                try? fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
            } else {
                // Unknown entry type: consume its content and move on.
                if paddedSize > 0 { _ = try readExactly(handle, paddedSize) }
            }
        }
    }

    private static func readExactly(_ handle: FileHandle, _ count: Int) throws -> Data? {
        if count == 0 { return Data() }
        var data = Data()
        data.reserveCapacity(count)
        while data.count < count {
            let chunk = try handle.read(upToCount: count - data.count)
            guard let chunk, !chunk.isEmpty else { break }
            data.append(chunk)
        }
        return data
    }

    private static func field(_ h: [UInt8], _ offset: Int, _ length: Int) -> String {
        let end = min(h.count, offset + length)
        guard offset < end else { return "" }
        var bytes: [UInt8] = []
        for byte in h[offset..<end] {
            if byte == 0 { break }
            bytes.append(byte)
        }
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    private static func parseOctal(_ h: [UInt8], _ offset: Int, _ length: Int) -> Int {
        let end = min(h.count, offset + length)
        guard offset < end else { return 0 }
        let bytes = Array(h[offset..<end])
        if let first = bytes.first, first & 0x80 != 0 {
            var value = 0
            for (index, byte) in bytes.enumerated() {
                let part = index == 0 ? (byte & 0x7F) : byte
                value = (value << 8) | Int(part)
            }
            return value
        }
        var value = 0
        var started = false
        for byte in bytes {
            if byte >= 48 && byte <= 55 {
                started = true
                value = value * 8 + Int(byte - 48)
            } else if byte == 32 && !started {
                continue
            } else {
                break
            }
        }
        return value
    }

    private static func parsePax(_ data: Data) -> [String: String] {
        var result: [String: String] = [:]
        var index = data.startIndex
        while index < data.endIndex {
            guard let space = data[index...].firstIndex(of: 0x20) else { break }
            let lengthText = String(decoding: data[index..<space], as: UTF8.self)
            guard let length = Int(lengthText), length > 0 else { break }
            let recordEnd = data.index(index, offsetBy: length, limitedBy: data.endIndex) ?? data.endIndex
            var record = data[data.index(after: space)..<recordEnd]
            if let nul = record.firstIndex(of: 0) { record = record[..<nul] }
            let text = String(decoding: record, as: UTF8.self)
            if let eq = text.firstIndex(of: "=") {
                let key = String(text[..<eq])
                let value = String(text[text.index(after: eq)...]).trimmingCharacters(in: .newlines)
                result[key] = value
            }
            index = recordEnd
        }
        return result
    }

    private static func trimNul(_ text: String) -> String {
        var value = text
        while let last = value.last, last == "\0" { value.removeLast() }
        return value
    }
}
