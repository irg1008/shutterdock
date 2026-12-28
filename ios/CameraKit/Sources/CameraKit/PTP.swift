import Foundation

/// Picture Transfer Protocol, shared by the X30 and the Nikons. Each wraps it in its own packets.
enum PTP {
    static let openSession: UInt16 = 0x1002
    static let closeSession: UInt16 = 0x1003
    static let getStorageIDs: UInt16 = 0x1004
    static let getHandles: UInt16 = 0x1007
    static let getObjectInfo: UInt16 = 0x1008
    static let getThumbnail: UInt16 = 0x100A
    static let getPartialObject: UInt16 = 0x101B
    static let ok: UInt16 = 0x2001
    /// Larger requests make Nikon cameras stall.
    static let chunk = 0x100000
}

struct ObjectInfo: Sendable {
    let handle: UInt32
    let format: UInt16
    let size: Int
    let width: Int
    let height: Int
    let name: String
    let date: String
    let orientation: Int

    init?(handle: UInt32, _ data: Data) {
        let bytes = Bytes(data)
        guard bytes.count >= 52 else { return nil }
        self.handle = handle
        format = bytes.u16(4)
        size = Int(bytes.u32(8))
        width = Int(bytes.u32(26))
        height = Int(bytes.u32(30))
        let (name, next) = bytes.text(52)
        self.name = name
        let (date, afterDate) = bytes.text(next)
        self.date = date
        // The X30 writes "Orientation:8" in the last text, after an empty one.
        let keywords = bytes.text(bytes.text(afterDate).1).0
        orientation = keywords.firstMatch(of: /Orientation:([1-8])/).flatMap { Int($0.1) } ?? 1
    }

    var kind: CameraFile.Kind? {
        let parts = name.uppercased().split(separator: ".")
        guard parts.count > 1, let suffix = parts.last else { return format == 0x3801 ? .jpeg : nil }
        if CameraFile.rawExtensions.contains(String(suffix)) { return .raw }
        if CameraFile.videoExtensions.contains(String(suffix)) { return .video }
        return suffix == "JPG" || suffix == "JPEG" ? .jpeg : nil
    }

    /// Cameras write 20261228T140424, in their own local time.
    var parsedDate: Date? {
        let digits = date.filter(\.isNumber).prefix(14)
        guard digits.count == 14 else { return nil }
        let numbers = Array(digits.utf8).map { Int($0) - 48 }
        func number(_ range: Range<Int>) -> Int { numbers[range].reduce(0) { $0 * 10 + $1 } }
        let parts = DateComponents(
            year: number(0..<4), month: number(4..<6), day: number(6..<8),
            hour: number(8..<10), minute: number(10..<12), second: number(12..<14)
        )
        return Calendar(identifier: .gregorian).date(from: parts)
    }
}

/// Joins the RAW and JPEG of the same shot, which cameras list next to each other.
struct ShotBuilder {
    private var pending: Shot?

    /// Add the next file, and get back the previous shot once it is known to be complete.
    mutating func add(_ info: ObjectInfo, sizeIsReal: Bool, hasPreview: Bool) -> Shot? {
        guard let kind = info.kind else { return nil }
        let stem = info.name.split(separator: ".").first.map(String.init) ?? info.name
        let id = "\(stem)-\(info.date)" + (kind == .video ? "-video" : "")
        let file = CameraFile(
            kind: kind, name: info.name, size: sizeIsReal ? info.size : nil, location: .handle(info.handle)
        )
        if kind != .video, var shot = pending, shot.id == id, (kind == .raw ? shot.raw : shot.jpeg) == nil {
            if kind == .raw { shot.raw = file } else { shot.jpeg = file }
            pending = shot
            return nil
        }
        let isSideways = info.orientation > 4
        let (width, height) = isSideways ? (info.height, info.width) : (info.width, info.height)
        defer {
            pending = Shot(
                id: id, name: stem, date: info.parsedDate,
                width: width > 0 ? width : nil, height: height > 0 ? height : nil,
                jpeg: kind == .jpeg ? file : nil, raw: kind == .raw ? file : nil,
                video: kind == .video ? file : nil,
                thumbnail: .handle(info.handle), preview: hasPreview ? .handle(info.handle) : nil,
                orientation: info.orientation
            )
        }
        return pending
    }

    mutating func finish() -> Shot? {
        defer { pending = nil }
        return pending
    }
}

/// Writes a file in pieces, and checks that it is whole and of the right type.
func fetchFile(
    _ file: CameraFile, size: Int, to folder: URL, progress: ProgressHandler,
    isolation: isolated (any Actor)? = #isolation,
    piece: (_ offset: UInt32, _ length: UInt32) async throws -> Data
) async throws -> DownloadedFile {
    // PTP counts in 32 bits, and cameras answer with the highest number for anything larger.
    guard size < UInt32.max else { throw CameraError.tooLarge(file.name) }
    let url = file.destination(in: folder)
    FileManager.default.createFile(atPath: url.path, contents: nil)
    let output = try FileHandle(forWritingTo: url)
    defer { try? output.close() }
    var received = 0
    var longestSide: Int?
    while received < size {
        try Task.checkCancellation()
        let data = try await piece(UInt32(received), UInt32(min(PTP.chunk, size - received)))
        if data.isEmpty { break }
        if received == 0 {
            try file.checkStart(data)
            longestSide = file.kind == .jpeg ? data.jpegLongestSide : nil
        }
        try output.write(contentsOf: data)
        received += data.count
        progress(Received(done: received, total: size))
    }
    guard size > 0, received == size else { throw CameraError.incomplete(file.name) }
    return DownloadedFile(url: url, isReduced: longestSide.map { $0 < 3000 } ?? false)
}
