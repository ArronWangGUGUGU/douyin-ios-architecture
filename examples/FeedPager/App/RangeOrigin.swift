import Foundation
import Network

// 仅监听回环地址。只接受客户端发出的固定资源名和单段 Range，不作为通用文件服务器。
final class RangeOrigin {
    private let queue = DispatchQueue(label: "feed.loopback")
    private let listener: NWListener
    private let files: [String: URL]
    private var connections = [ObjectIdentifier: NWConnection]()

    init(clips: [FeedVideo]) throws {
        files = Dictionary(uniqueKeysWithValues: clips.map { ("/" + $0.id, $0.url) })
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    func start(_ ready: @escaping (Result<UInt16, Error>) -> Void) {
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                if let port = self?.listener.port?.rawValue { DispatchQueue.main.async { ready(.success(port)) } }
            case .failed(let error): DispatchQueue.main.async { ready(.failure(error)) }
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            let key = ObjectIdentifier(connection)
            self.connections[key] = connection
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .cancelled, .failed: self?.connections[key] = nil
                default: break
                }
            }
            connection.start(queue: self.queue)
            self.receive(connection, header: Data())
        }
        listener.start(queue: queue)
    }

    private func receive(_ connection: NWConnection, header: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] bytes, _, done, error in
            guard let self, let bytes, error == nil, header.count + bytes.count <= 8192 else {
                connection.cancel()
                return
            }
            let data = header + bytes
            let text = String(decoding: data, as: UTF8.self)
            guard text.contains("\r\n\r\n") else {
                if done { connection.cancel() } else { self.receive(connection, header: data) }
                return
            }
            let response = self.response(to: text)
            // 每段附加固定等待，模拟不同传输条件。TCP 本身仍是本机真实请求。
            let slow = text.lowercased().contains("\r\nx-demo-slow: 1\r\n")
            self.queue.asyncAfter(deadline: .now() + (slow ? 0.60 : 0.16)) {
                connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    private func response(to header: String) -> Data {
        let lines = header.components(separatedBy: "\r\n")
        let request = lines[0].split(separator: " ")
        let invalid = Data("HTTP/1.1 416 Range Not Satisfiable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        guard request.count == 3, request[0] == "GET", let url = files[String(request[1])],
              let range = lines.first(where: { $0.lowercased().hasPrefix("range: bytes=") }),
              let file = try? FileHandle(forReadingFrom: url) else { return invalid }
        defer { try? file.close() }
        let parts = range.dropFirst("range: bytes=".count).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, let start = Int(parts[0]), let end = Int(parts[1]),
              start >= 0, end >= start, end - start < 128 * 1024,
              let length = try? file.seekToEnd(), end < length,
              (try? file.seek(toOffset: UInt64(start))) != nil,
              let data = try? file.read(upToCount: end - start + 1), data.count == end - start + 1 else { return invalid }
        let response = "HTTP/1.1 206 Partial Content\r\nContent-Type: video/mp4\r\nAccept-Ranges: bytes\r\nContent-Range: bytes \(start)-\(end)/\(length)\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        return Data(response.utf8) + data
    }

    func stop() {
        listener.cancel()
        queue.async { [self] in
            for connection in connections.values { connection.cancel() }
            connections.removeAll()
        }
    }
}
