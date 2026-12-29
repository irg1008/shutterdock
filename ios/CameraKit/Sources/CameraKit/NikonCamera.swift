import Foundation

/// Nikon D5300 and 1 V3: standard PTP/IP. The quirks come from airnef's documentation
/// (https://github.com/horshack-dpreview/airnef), tested on the real cameras.
actor NikonCamera: CameraSession {
    private enum Packet {
        static let introduce: UInt32 = 1
        static let introduced: UInt32 = 2
        static let openEvents: UInt32 = 3
        static let eventsOpen: UInt32 = 4
        static let request: UInt32 = 6
        static let response: UInt32 = 7
        static let dataStart: UInt32 = 9
        static let data: UInt32 = 10
        static let dataEnd: UInt32 = 12
        static let probe: UInt32 = 13
        static let probeReply: UInt32 = 14
    }

    private static let getPreview: UInt16 = 0x90C4
    private static let clientID: [UInt8] = [
        0x4D, 0x45, 0x49, 0x30, 0x01, 0x00, 0x10, 0x00, 0x80, 0x01, 0x0A, 0x1B, 0x2C, 0x3D, 0x4E, 0x5F,
    ]

    private let endpoint: Endpoint
    private let turn = Turnstile()
    private var channel: TCPChannel?
    private var events: TCPChannel?
    private var transaction: UInt32 = 0
    private var sessionStarted: ContinuousClock.Instant?
    /// Oldest first, as the camera lists them. Taken from the end.
    private var handles: [UInt32] = []
    private var builder = ShotBuilder()
    /// Read but not handed out yet, so that a cancelled request loses nothing.
    private var ready: [Shot] = []
    private var orientations: [UInt32: Int] = [:]

    init(_ endpoint: Endpoint) { self.endpoint = endpoint }

    func connect(step: @escaping @Sendable (ConnectionStep) -> Void) async throws {
        await turn.enter()
        defer { turn.leave() }
        step(.reaching)
        transaction = 0
        handles = []
        builder = ShotBuilder()
        ready = []
        orientations = [:]
        do {
            try await introduce()
            step(.preparing)
            for storage in Bytes(try await request(PTP.getStorageIDs)).list() where storage & 0xFFFF != 0 {
                // The lower half is zero when a slot has no card.
                handles += Bytes(try await request(PTP.getHandles, [storage, 0, 0])).list()
            }
        } catch {
            await hangUp()
            throw error
        }
    }

    func nextShots(_ limit: Int) async throws -> [Shot] {
        await turn.enter()
        defer { turn.leave() }
        while ready.count < limit, let handle = handles.last {
            try Task.checkCancellation()
            let info: ObjectInfo?
            do {
                info = ObjectInfo(handle: handle, try await request(PTP.getObjectInfo, [handle]))
            } catch CameraError.refused {
                info = nil
            }
            handles.removeLast()
            if let info, let shot = builder.add(info, sizeIsReal: true, hasPreview: true) { ready.append(shot) }
        }
        if handles.isEmpty, let last = builder.finish() { ready.append(last) }
        return ready.takeFirst(limit)
    }

    func thumbnail(of shot: Shot) async throws -> Data { try await small(PTP.getThumbnail, shot.thumbnail) }

    func preview(of shot: Shot) async throws -> Data {
        do {
            return try await small(Self.getPreview, shot.preview ?? shot.thumbnail)
        } catch CameraError.refused {
            return try await thumbnail(of: shot)
        }
    }

    func beginning(of shot: Shot) async throws -> Data {
        guard case .handle(let handle)? = (shot.jpeg ?? shot.raw)?.location else { throw CameraError.refused("details") }
        await turn.enter()
        defer { turn.leave() }
        try Task.checkCancellation()
        return try await request(PTP.getPartialObject, [handle, 0, UInt32(beginningLength)])
    }

    func download(
        _ file: CameraFile, to folder: URL, progress: @escaping ProgressHandler
    ) async throws -> DownloadedFile {
        guard case .handle(let handle) = file.location else { throw CameraError.refused("file") }
        await turn.enter(first: true)
        defer { turn.leave() }
        if file.isFromRAW {
            return try await makeJPEG(file, to: folder, progress: progress) { offset, length in
                try await request(PTP.getPartialObject, [handle, UInt32(offset), UInt32(length)])
            } original: { parts in
                guard let info = ObjectInfo(handle: handle, try await request(PTP.getObjectInfo, [handle])) else {
                    throw CameraError.refused(file.name)
                }
                let raw = CameraFile(kind: .raw, name: info.name, size: info.size, location: file.location)
                return try await fetchFile(raw, size: info.size, to: parts, progress: progress) { offset, length in
                    try await request(PTP.getPartialObject, [handle, offset, length])
                }.url
            }
        }
        guard let size = file.size else { throw CameraError.refused("file") }
        return try await fetchFile(file, size: size, to: folder, progress: progress) { offset, length in
            try await request(PTP.getPartialObject, [handle, offset, length])
        }
    }

    func disconnect() async {
        await turn.enter()
        defer { turn.leave() }
        await hangUp()
    }

    private func small(_ code: UInt16, _ location: CameraFile.Location?) async throws -> Data {
        guard case .handle(let handle) = location else { throw CameraError.refused("thumbnail") }
        await turn.enter()
        defer { turn.leave() }
        try Task.checkCancellation()
        let data = try await request(code, [handle])
        return data.oriented(try await orientation(of: handle))
    }

    /// Only the photo itself says how the camera was held, right at its start.
    private func orientation(of handle: UInt32) async throws -> Int {
        if let known = orientations[handle] { return known }
        var found = 1
        do {
            found = try await request(PTP.getPartialObject, [handle, 0, 4096]).exifOrientation ?? 1
        } catch CameraError.refused {}
        orientations[handle] = found
        return found
    }

    // MARK: - Starting and ending

    private func introduce() async throws {
        let channel = try await TCPChannel.open(endpoint)
        self.channel = channel
        var hello = Data(Self.clientID)
        for unit in "ShutterDock\0".utf16 { hello.append(le: unit) }
        hello.append(le: UInt32(0x10000))
        let number = Bytes(try await exchange(channel, Packet.introduce, hello, Packet.introduced)).u32(4)

        guard let events = try? await TCPChannel.open(host: endpoint.host, port: endpoint.port) else {
            throw CameraError.connectionLost
        }
        self.events = events
        _ = try await exchange(events, Packet.openEvents, Data(le: [number]), Packet.eventsOpen)
        // Without this, Nikon cameras can hang when the session opens.
        _ = try await exchange(events, Packet.probe, Data(), Packet.probeReply)

        do {
            _ = try await request(PTP.openSession, [number == 0 ? 1 : number])
        } catch CameraError.refused where number > 1 {
            _ = try await request(PTP.openSession, [1])
        }
        sessionStarted = .now
    }

    private func exchange(_ channel: TCPChannel, _ kind: UInt32, _ body: Data, _ expected: UInt32) async throws -> Data {
        try await channel.send(packet(kind, body))
        let reply = try await channel.packet(timeout: 30)
        guard Bytes(reply).u32(0) == expected else {
            throw CameraError.wrongMode(
                String(localized: "The camera refused the connection. Turn its wifi off and on, and make sure no other phone is using it.", bundle: .main)
            )
        }
        return reply
    }

    private func hangUp() async {
        if let sessionStarted, channel != nil {
            // Ending a session within a second can leave Nikon wifi stuck.
            let wait = sessionStarted + .seconds(1) - .now
            if wait > .zero { await Task.detached { try? await Task.sleep(for: wait) }.value }
            _ = try? await request(PTP.closeSession, timeout: 3)
        }
        sessionStarted = nil
        events?.close()
        channel?.close()
        events = nil
        channel = nil
    }

    // MARK: - Requests

    private func packet(_ kind: UInt32, _ body: Data = Data()) -> Data {
        Data(le: [UInt32(8 + body.count), kind]) + body
    }

    private func request(
        _ code: UInt16, _ parameters: [UInt32] = [], timeout: Double = 30
    ) async throws -> Data {
        guard let channel else { throw CameraError.connectionLost }
        let start = ContinuousClock.now
        let number = transaction
        transaction += 1
        var body = Data(le: [1])
        body.append(le: code)
        body.append(le: number)
        try await channel.send(packet(Packet.request, body + Data(le: parameters)))
        var received = Data()
        while true {
            let reply = try await channel.packet(timeout: timeout)
            let bytes = Bytes(reply)
            switch bytes.u32(0) {
            case Packet.dataStart: break
            case Packet.data, Packet.dataEnd: received.append(reply.dropFirst(8))
            case Packet.probe: try await channel.send(packet(Packet.probeReply))
            case Packet.response where bytes.u32(6) == number:
                let place = parameters.dropFirst().map(String.init).joined(separator: " ")
                Timings.shared.add("0x\(String(code, radix: 16)) \(place)", bytes: received.count, since: start)
                guard bytes.u16(4) == PTP.ok else { throw CameraError.refused(String(bytes.u16(4), radix: 16)) }
                return received
            default:
                channel.close()
                throw CameraError.connectionLost
            }
        }
    }
}
