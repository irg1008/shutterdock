import Foundation
import Network

/// A plain TCP connection over the camera's wifi, read in length-prefixed packets.
final class TCPChannel: Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "camera")

    private init(_ connection: NWConnection) { self.connection = connection }

    static func open(host: String, port: UInt16, timeout: Double = 5) async throws -> TCPChannel {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.preferNoProxies = true
        // The camera's wifi has no internet, so iOS might otherwise prefer mobile data.
        if host != "127.0.0.1" { parameters.requiredInterfaceType = .wifi }
        let connection = NWConnection(host: .init(host), port: .init(integerLiteral: port), using: parameters)
        let channel = TCPChannel(connection)
        let once = Once()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.first() { continuation.resume() }
                case .waiting(let error), .failed(let error):
                    connection.cancel()
                    if once.first() { continuation.resume(throwing: error) }
                case .cancelled:
                    if once.first() { continuation.resume(throwing: CameraError.unreachable) }
                default: break
                }
            }
            connection.start(queue: channel.queue)
            channel.queue.asyncAfter(deadline: .now() + timeout) {
                guard once.first() else { return }
                connection.cancel()
                continuation.resume(throwing: CameraError.unreachable)
            }
        }
        return channel
    }

    /// Keeps trying, because cameras refuse connections for a while after their wifi starts.
    static func open(_ endpoint: Endpoint) async throws -> TCPChannel {
        let deadline = ContinuousClock.now + .seconds(endpoint.patience)
        while true {
            do {
                return try await open(host: endpoint.host, port: endpoint.port)
            } catch {
                try Task.checkCancellation()
                if ContinuousClock.now > deadline { throw CameraError.unreachable }
            }
            try await Task.sleep(for: .seconds(1))
        }
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if error == nil { continuation.resume() } else { continuation.resume(throwing: CameraError.connectionLost) }
            })
        }
    }

    /// The next packet, without its length.
    func packet(timeout: Double) async throws -> Data {
        // Cancelling the connection makes a stuck read fail, so nothing waits forever.
        let watchdog = Task { [connection] in
            try await Task.sleep(for: .seconds(timeout))
            connection.cancel()
        }
        defer { watchdog.cancel() }
        let length = Int(Bytes(try await read(4)).u32(0))
        guard (8...64 * 1024 * 1024).contains(length) else {
            connection.cancel()
            throw CameraError.connectionLost
        }
        return try await read(length - 4)
    }

    /// Takes what has arrived each time. Waiting for a whole megabyte at once can fill the
    /// connection's buffer, which makes the camera pause.
    private func read(_ length: Int) async throws -> Data {
        var data = Data(capacity: length)
        while data.count < length { data += try await receive(atMost: length - data.count) }
        return data
    }

    private func receive(atMost length: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Data, any Error>) in
            connection.receive(minimumIncompleteLength: 1, maximumLength: length) { data, _, _, _ in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: CameraError.connectionLost)
                }
            }
        }
    }

    func close() { connection.cancel() }
}
