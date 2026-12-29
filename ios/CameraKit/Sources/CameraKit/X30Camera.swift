import Foundation

/// Fujifilm X30: PTP over TCP, with Fujifilm's own steps to reach the photos.
/// Learned from libfuji (https://github.com/petabyt/libfuji, MIT) and tested on the real camera.
actor X30Camera: CameraSession {
    private enum Property {
        static let events: UInt16 = 0xD212
        static let photoCount: UInt16 = 0xD222
        /// 1 makes the camera send a copy of 400 to 800 KB, as Fujifilm's own app uses for viewing.
        static let smallCopies: UInt16 = 0xD226
        static let realSizes: UInt16 = 0xD227
        static let photoCountRemote: UInt16 = 0xD401
        static let cameraState: UInt16 = 0xDF00
        static let clientState: UInt16 = 0xDF01
        static let imageVersion: UInt16 = 0xDF21
        static let viewVersion: UInt16 = 0xDF22
        static let remoteVersion: UInt16 = 0xDF24
        static let remoteViewVersion: UInt16 = 0xDF25
    }

    private static let getProperty: UInt16 = 0x1015
    private static let setProperty: UInt16 = 0x1016
    private static let endLiveView: UInt16 = 0x1018
    private static let startLiveView: UInt16 = 0x101C
    private static let getPropertyList: UInt16 = 0x902B
    private static let remoteState: UInt32 = 6

    private let endpoint: Endpoint
    private let turn = Turnstile()
    private var channel: TCPChannel?
    private var extraChannels: [TCPChannel] = []
    private var transaction: UInt32 = 0
    private var greetedName: String?
    private var values: [UInt16: UInt32] = [:]
    private var photoCount: UInt32 = 0
    private var nextHandle: UInt32 = 1
    private var builder = ShotBuilder()
    /// Read but not handed out yet, so that a cancelled request loses nothing.
    private var ready: [Shot] = []
    /// The camera's own value for smallCopies. Nil inside when it doesn't have the setting.
    private var usualCopies: UInt16??
    private var sendsSmallCopies = false
    private var smallCopiesFail = false
    /// Full photos already fetched for viewing, so downloading them needs no second transfer.
    private var viewed: [(file: CameraFile, data: Data)] = []

    init(_ endpoint: Endpoint) { self.endpoint = endpoint }

    func connect(step: @escaping @Sendable (ConnectionStep) -> Void) async throws {
        await turn.enter()
        defer { turn.leave() }
        do {
            try await start(remote: true, step: step)
        } catch CameraError.connectionLost, CameraError.refused {
            // Seen as a timeout on some attempts. Simple viewing needs fewer steps.
            await hangUp()
            try await Task.sleep(for: .seconds(2))
            try await start(remote: false, step: step)
        }
    }

    /// The camera says its own name, which costs no request.
    func model(from shot: Shot?) -> String? { greetedName.map { "\(Brand.fujifilm.name) \($0)" } }

    func nextShots(_ limit: Int) async throws -> [Shot] {
        await turn.enter()
        defer { turn.leave() }
        while ready.count < limit, nextHandle <= photoCount {
            try Task.checkCancellation()
            let info = try await describe(nextHandle)
            nextHandle += 1
            // The size is a placeholder until realSizes is set for a download.
            if let info, let shot = builder.add(info, sizeIsReal: false, hasPreview: false) { ready.append(shot) }
        }
        if nextHandle > photoCount, let last = builder.finish() { ready.append(last) }
        return ready.takeFirst(limit)
    }

    func thumbnail(of shot: Shot) async throws -> Data {
        guard case .handle(let handle) = shot.thumbnail else { throw CameraError.refused("thumbnail") }
        await turn.enter()
        defer { turn.leave() }
        try Task.checkCancellation()
        return try await request(PTP.getThumbnail, [handle]).oriented(shot.orientation)
    }

    func preview(of shot: Shot) async throws -> Data {
        guard let file = shot.jpeg else { return try await thumbnail(of: shot) }
        if let known = viewed.first(where: { $0.file == file }) { return known.data }
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        if try await hasSmallCopies() {
            do {
                let result = try await transfer(file, small: true, to: folder, progress: { _ in })
                return try Data(contentsOf: result.url).oriented(shot.orientation)
            } catch CameraError.refused, CameraError.incomplete {
                // Not seen on the real camera yet. The original always works.
                smallCopiesFail = true
            }
        }
        let result = try await transfer(file, small: false, to: folder, progress: { _ in })
        let data = try Data(contentsOf: result.url)
        viewed = viewed.suffix(4) + [(file, data)]
        return data.oriented(shot.orientation)
    }

    func beginning(of shot: Shot) async throws -> Data {
        guard let file = shot.jpeg, case .handle(let handle) = file.location else { throw CameraError.refused("details") }
        if let known = viewed.first(where: { $0.file == file }) { return known.data.prefix(beginningLength) }
        return try await prepared(small: false) {
            try await request(PTP.getPartialObject, [handle, 0, UInt32(beginningLength)])
        }
    }

    func download(
        _ file: CameraFile, to folder: URL, progress: @escaping ProgressHandler
    ) async throws -> DownloadedFile {
        if let known = viewed.first(where: { $0.file == file }) {
            let url = file.destination(in: folder)
            try known.data.write(to: url)
            progress(Received(done: known.data.count, total: known.data.count))
            return DownloadedFile(url: url, isReduced: known.data.jpegLongestSide.map { $0 < 3000 } ?? false)
        }
        return try await transfer(file, small: false, first: true, to: folder, progress: progress)
    }

    func size(of file: CameraFile) async throws -> Int? {
        guard case .handle(let handle) = file.location else { return nil }
        // Without the preparation, the camera answers with a placeholder.
        return try await prepared(small: false) { try await describe(handle)?.size }
    }

    private func hasSmallCopies() async throws -> Bool {
        await turn.enter()
        defer { turn.leave() }
        if smallCopiesFail { return false }
        if usualCopies == nil {
            usualCopies = .some(try await get(Property.smallCopies).map { UInt16(truncatingIfNeeded: $0) })
        }
        return usualCopies.flatMap(\.self) != nil
    }

    private func transfer(
        _ file: CameraFile, small: Bool, first: Bool = false, to folder: URL, progress: @escaping ProgressHandler
    ) async throws -> DownloadedFile {
        guard case .handle(let handle) = file.location else { throw CameraError.refused("file") }
        return try await prepared(small: small, first: first) {
            // Numbers move when a photo is taken after the list was read.
            guard let info = try await describe(handle), info.name == file.name else {
                throw CameraError.refused(file.name)
            }
            return try await fetchFile(file, size: info.size, to: folder, progress: progress) { offset, length in
                try await request(PTP.getPartialObject, [handle, offset, length])
            }
        }
    }

    /// Sets the camera up to send file contents, and sets it back afterwards.
    private func prepared<T: Sendable>(
        small: Bool, first: Bool = false, _ work: () async throws -> T
    ) async throws -> T {
        await turn.enter(first: first)
        defer { turn.leave() }
        try Task.checkCancellation()
        try await update()
        if small {
            sendsSmallCopies = true
            try await set(Property.smallCopies, UInt16(1))
        } else {
            // Never save a small copy as if it were the original.
            try await sendOriginals()
        }
        try await set(Property.realSizes, UInt16(1))
        let result: Result<T, any Error>
        do {
            result = .success(try await work())
        } catch {
            result = .failure(error)
        }
        // Also after a cancelled or failed download, or the camera keeps the changed setting.
        try? await update()
        try? await set(Property.realSizes, UInt16(0))
        try? await sendOriginals()
        return try result.get()
    }

    private func sendOriginals() async throws {
        guard sendsSmallCopies, let usual = usualCopies.flatMap(\.self) else { return }
        try await set(Property.smallCopies, usual)
        sendsSmallCopies = false
    }

    func disconnect() async {
        await turn.enter()
        defer { turn.leave() }
        await hangUp()
    }

    // MARK: - Starting

    private func start(remote: Bool, step: @Sendable (ConnectionStep) -> Void) async throws {
        step(.reaching)
        transaction = 0
        values = [:]
        nextHandle = 1
        builder = ShotBuilder()
        ready = []
        usualCopies = nil
        sendsSmallCopies = false
        channel = try await TCPChannel.open(endpoint)
        do {
            try await introduce(step: step)
            // The camera ignores a session opened less than 50 ms after the introduction.
            try await Task.sleep(for: .milliseconds(200))
            _ = try await request(PTP.openSession, [1])
            let state = try await waitForAccess(step: step)
            step(.preparing)
            try await enterGallery(remote: remote && state == Self.remoteState)
        } catch {
            await hangUp()
            throw error
        }
        photoCount = [Property.photoCount, Property.photoCountRemote].compactMap { values[$0] }.first { $0 > 0 } ?? 0
    }

    private func introduce(step: @Sendable (ConnectionStep) -> Void) async throws {
        guard let channel else { throw CameraError.connectionLost }
        var name = Data()
        for unit in "ShutterDock".utf16 { name.append(le: unit) }
        name.append(Data(count: 54 - name.count))
        let hello = Data(le: [82, 1, 0x8F53_E4F2, 0x5D48_A5AD, 0x0B7F_B287, 0xD0DE_D5D3, 0]) + name
        // It answers "busy" for a few seconds, or until someone presses OK on it.
        for attempt in 0..<60 {
            let reply: Data
            do {
                try await channel.send(hello)
                reply = try await channel.packet(timeout: attempt == 0 ? endpoint.firstAnswer : 60)
            } catch where attempt == 0 {
                throw CameraError.unreachable
            }
            if Bytes(reply).u32(0) == 2 {
                let units = stride(from: 24, to: reply.count - 1, by: 2).map { Bytes(reply).u16($0) }.prefix { $0 != 0 }
                greetedName = units.isEmpty ? nil : String(decoding: units, as: UTF16.self)
                return
            }
            if attempt == 1 { step(.waitingForCamera) }
            try await Task.sleep(for: .seconds(1))
        }
        throw CameraError.notAllowed
    }

    private func waitForAccess(step: @Sendable (ConnectionStep) -> Void) async throws -> UInt32 {
        for attempt in 0..<300 {
            try await update()
            switch values[Property.cameraState] ?? 0 {
            case 0: break
            case 1:
                throw CameraError.wrongMode(
                    String(localized: "The camera is sending photos picked on its own screen. Start WIRELESS COMMUNICATION from its shooting screen or playback menu instead.", bundle: .main)
                )
            case 3:
                throw CameraError.wrongMode(String(localized: "The camera is in PC AUTO SAVE. Use WIRELESS COMMUNICATION instead.", bundle: .main))
            case let state: return state
            }
            if attempt == 5 { step(.waitingForCamera) }
            try await Task.sleep(for: .milliseconds(200))
        }
        throw CameraError.notAllowed
    }

    private func enterGallery(remote: Bool) async throws {
        _ = try await get(Property.imageVersion)
        let viewVersion = try await get(Property.viewVersion)
        guard remote, try await get(Property.remoteVersion) != nil else {
            try await set(Property.clientState, UInt16(2))
            try await update()
            if let viewVersion { try await set(Property.viewVersion, viewVersion) }
            return
        }
        try await set(Property.clientState, UInt16(5))
        try await update()
        try await set(Property.remoteVersion, UInt32(0x2000C))
        do { _ = try await request(Self.getPropertyList) } catch CameraError.refused {}
        // Photos only appear after live view has run once. This doesn't take a photo.
        _ = try await request(Self.startLiveView, [0, 0])
        let liveView = transaction
        try await update()
        try await Task.sleep(for: .milliseconds(100))
        for port in [endpoint.port + 1, endpoint.port + 2] {
            guard let extra = try? await TCPChannel.open(host: endpoint.host, port: port) else {
                throw CameraError.connectionLost
            }
            extraChannels.append(extra)
        }
        try await update()
        _ = try await request(Self.endLiveView, [liveView])
        try await update()
        try await set(Property.cameraState, UInt16(6))
        try await update()
        try await update()
        try await set(Property.clientState, UInt16(11))
        try await update()
        if try await get(Property.remoteViewVersion) != nil {
            try await set(Property.remoteViewVersion, UInt32(5))
        }
        try await update()
    }

    private func hangUp() async {
        if let channel {
            _ = try? await request(PTP.closeSession, timeout: 3)
            try? await channel.send(Data(le: [8, 0xFFFF_FFFF]))
            channel.close()
        }
        for extra in extraChannels { extra.close() }
        extraChannels = []
        channel = nil
    }

    // MARK: - Requests

    private func describe(_ handle: UInt32) async throws -> ObjectInfo? {
        do {
            return ObjectInfo(handle: handle, try await request(PTP.getObjectInfo, [handle]))
        } catch CameraError.refused {
            return nil
        }
    }

    private func update() async throws {
        let bytes = Bytes(try await request(Self.getProperty, [UInt32(Property.events)]))
        for index in 0..<min(Int(bytes.u16(0)), max(0, bytes.count - 2) / 6) {
            values[bytes.u16(2 + 6 * index)] = bytes.u32(4 + 6 * index)
        }
    }

    /// The value of a property, or nil if this camera doesn't have it.
    private func get(_ property: UInt16) async throws -> UInt32? {
        do {
            let data = try await request(Self.getProperty, [UInt32(property)])
            let bytes = Bytes(data)
            return bytes.count >= 4 ? bytes.u32(0) : bytes.count >= 2 ? UInt32(bytes.u16(0)) : nil
        } catch CameraError.refused {
            return nil
        }
    }

    private func set<T: FixedWidthInteger & Sendable>(_ property: UInt16, _ value: T) async throws {
        var data = Data()
        data.append(le: value)
        _ = try await request(Self.setProperty, [UInt32(property)], data: data)
    }

    private func request(
        _ code: UInt16, _ parameters: [UInt32] = [], data: Data? = nil, timeout: Double = 30
    ) async throws -> Data {
        guard let channel else { throw CameraError.connectionLost }
        transaction += 1
        let number = transaction
        func header(_ length: Int, _ kind: UInt16) -> Data {
            var header = Data(le: [UInt32(12 + length)])
            header.append(le: kind)
            header.append(le: code)
            header.append(le: number)
            return header
        }
        try await channel.send(header(4 * parameters.count, 1) + Data(le: parameters))
        if let data {
            await Self.pause(endpoint.dataGap)
            try await channel.send(header(data.count, 2) + data)
        }
        var received = Data()
        while true {
            let reply = try await channel.packet(timeout: timeout)
            let bytes = Bytes(reply)
            guard bytes.u32(4) == number, [2, 3].contains(bytes.u16(0)) else {
                channel.close()
                throw CameraError.connectionLost
            }
            if bytes.u16(0) == 2 {
                received = Data(reply.dropFirst(8))
            } else if bytes.u16(2) == PTP.ok {
                return received
            } else {
                throw CameraError.refused(String(bytes.u16(2), radix: 16))
            }
        }
    }

    /// Unlike Task.sleep, still waits in a cancelled task, so a request is never sent by halves.
    private static func pause(_ duration: Duration) async {
        await Task.detached { try? await Task.sleep(for: duration) }.value
    }
}
