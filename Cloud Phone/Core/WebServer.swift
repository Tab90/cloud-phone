import Foundation
import Network

/// Tiny HTTP/1.1 server (NWListener) used to serve the web dashboard from the app.
final class WebServer {
    struct Request {
        let method: String
        let path: String
        let query: [String: String]
        let body: Data
    }

    struct Response {
        let status: Int
        let contentType: String
        let body: Data
    }

    var handler: ((Request, @escaping (Response) -> Void) -> Void)?

    let port: UInt16
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "cloudphone.webdashboard")

    init(port: UInt16) {
        self.port = port
    }

    func start() throws {
        guard listener == nil else { return }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw NSError(domain: "WebServer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid port"])
        }
        let newListener = try NWListener(using: parameters, on: nwPort)
        newListener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        newListener.start(queue: queue)
        listener = newListener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 128 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var current = buffer
            if let data, !data.isEmpty { current.append(data) }
            if let request = Self.parse(current) {
                if let handler = self.handler {
                    handler(request) { response in
                        self.send(response, on: connection)
                    }
                } else {
                    self.send(Response(status: 503, contentType: "text/plain; charset=utf-8", body: Data("offline".utf8)), on: connection)
                }
                return
            }
            if error != nil || isComplete || current.count > 4 * 1024 * 1024 {
                connection.cancel()
                return
            }
            self.receive(connection, buffer: current)
        }
    }

    private func send(_ response: Response, on connection: NWConnection) {
        let statusText: String
        switch response.status {
        case 200: statusText = "OK"
        case 204: statusText = "No Content"
        case 400: statusText = "Bad Request"
        case 404: statusText = "Not Found"
        case 405: statusText = "Method Not Allowed"
        case 503: statusText = "Service Unavailable"
        default: statusText = "Error"
        }
        var head = "HTTP/1.1 \(response.status) \(statusText)\r\n"
        head += "Content-Type: \(response.contentType)\r\n"
        head += "Content-Length: \(response.body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Access-Control-Allow-Origin: *\r\n"
        head += "Access-Control-Allow-Headers: Content-Type\r\n"
        head += "Access-Control-Allow-Methods: GET, POST, PUT, DELETE, OPTIONS\r\n"
        head += "Connection: close\r\n\r\n"
        var payload = Data(head.utf8)
        payload.append(response.body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func parse(_ buffer: Data) -> Request? {
        guard let headerRange = buffer.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerData = buffer.subdata(in: buffer.startIndex..<headerRange.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let method = String(parts[0]).uppercased()
        let target = String(parts[1])

        var contentLength = 0
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                if name == "content-length", let length = Int(value) {
                    contentLength = max(0, min(length, 4 * 1024 * 1024))
                }
            }
        }

        let bodyStart = headerRange.upperBound
        let available = buffer.count - (bodyStart - buffer.startIndex)
        guard available >= contentLength else { return nil }
        let body = contentLength > 0 ? buffer.subdata(in: bodyStart..<(bodyStart + contentLength)) : Data()

        var path = target
        var query: [String: String] = [:]
        if let queryIndex = target.firstIndex(of: "?") {
            path = String(target[..<queryIndex])
            let queryString = String(target[target.index(after: queryIndex)...])
            for pair in queryString.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                let key = String(kv[0]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(kv[0])
                let value = kv.count > 1
                    ? (String(kv[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String(kv[1]))
                    : ""
                query[key] = value
            }
        }
        path = path.removingPercentEncoding ?? path
        return Request(method: method, path: path, query: query, body: body)
    }
}
