import Foundation
import Synchronization

/// Lets one conversation with the camera happen at a time. An actor alone doesn't, because
/// other calls can start while it waits for a reply.
final class Turnstile: Sendable {
    private struct State {
        var busy = false
        var waiting: [CheckedContinuation<Void, Never>] = []
    }

    private let state = Mutex(State())

    func enter() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let free = state.withLock { state in
                if state.busy {
                    state.waiting.append(continuation)
                    return false
                }
                state.busy = true
                return true
            }
            if free { continuation.resume() }
        }
    }

    func leave() {
        let next = state.withLock { state -> CheckedContinuation<Void, Never>? in
            if state.waiting.isEmpty {
                state.busy = false
                return nil
            }
            return state.waiting.removeFirst()
        }
        next?.resume()
    }
}

/// True only for the first caller.
final class Once: Sendable {
    private let used = Mutex(false)

    func first() -> Bool {
        used.withLock { used in
            defer { used = true }
            return !used
        }
    }
}

/// Little-endian reading that never runs past the end.
struct Bytes {
    private let bytes: [UInt8]

    init(_ data: Data) { bytes = [UInt8](data) }

    var count: Int { bytes.count }

    func u16(_ offset: Int) -> UInt16 { UInt16(truncatingIfNeeded: number(offset, 2)) }
    func u32(_ offset: Int) -> UInt32 { number(offset, 4) }

    private func number(_ offset: Int, _ size: Int) -> UInt32 {
        guard offset + size <= bytes.count else { return 0 }
        return (0..<size).reduce(0) { $0 | UInt32(bytes[offset + $1]) << (8 * UInt32($1)) }
    }

    /// A length-prefixed UTF-16 text, and the offset after it.
    func text(_ offset: Int) -> (String, Int) {
        guard offset < bytes.count else { return ("", offset) }
        let length = Int(bytes[offset])
        let units = (0..<length).map { u16(offset + 1 + 2 * $0) }.prefix { $0 != 0 }
        return (String(decoding: units, as: UTF16.self), offset + 1 + 2 * length)
    }

    /// A count followed by that many numbers.
    func list() -> [UInt32] {
        let size = min(Int(u32(0)), max(0, count - 4) / 4)
        return (0..<size).map { u32(4 + 4 * $0) }
    }
}

extension Array {
    mutating func takeFirst(_ limit: Int) -> [Element] {
        defer { removeFirst(Swift.min(limit, count)) }
        return Array(prefix(limit))
    }
}

extension Data {
    mutating func append<T: FixedWidthInteger>(le value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    init(le values: [UInt32]) {
        self.init()
        for value in values { append(le: value) }
    }

    var isJPEG: Bool { starts(with: [0xFF, 0xD8, 0xFF]) }

    /// Fujifilm RAF, the TIFF header of Nikon NEF, and Panasonic's variant of it.
    var isRAW: Bool {
        starts(with: Array("FUJIFILMCCD-RAW".utf8)) || starts(with: [0x4D, 0x4D, 0, 0x2A])
            || starts(with: [0x49, 0x49, 0x2A, 0]) || starts(with: [0x49, 0x49, 0x55, 0])
    }

    /// MOV and MP4 files start with the length and name of their first part.
    var isVideo: Bool {
        guard count >= 8 else { return false }
        return ["ftyp", "moov", "mdat", "wide", "free", "skip", "pnot"]
            .contains(String(decoding: dropFirst(4).prefix(4), as: UTF8.self))
    }

    /// How the camera was held, from the start of a JPEG or RAW file. 1 is upright, 6 and 8 are on its side.
    var exifOrientation: Int? {
        var tiff = self
        if isJPEG {
            guard let exif = prefix(65536).range(of: Data("Exif\0\0".utf8)) else { return nil }
            tiff = self[exif.upperBound...]
        }
        let bytes = [UInt8](tiff.prefix(65536))
        let isLittle = bytes.starts(with: [0x49, 0x49])
        guard isLittle || bytes.starts(with: [0x4D, 0x4D]) else { return nil }
        func number(_ offset: Int, _ size: Int) -> Int {
            guard offset + size <= bytes.count else { return 0 }
            let part = bytes[offset..<offset + size]
            return (isLittle ? Array(part.reversed()) : Array(part)).reduce(0) { $0 << 8 | Int($1) }
        }
        let start = number(4, 4)
        for entry in 0..<number(start, 2) where number(start + 2 + 12 * entry, 2) == 0x112 {
            let value = number(start + 10 + 12 * entry, 2)
            return (1...8).contains(value) ? value : nil
        }
        return nil
    }

    /// The same JPEG, marked with how the camera was held unless it already says so.
    func oriented(_ orientation: Int) -> Data {
        guard (2...8).contains(orientation), isJPEG, exifOrientation == nil else { return self }
        let exif: [UInt8] = [0xFF, 0xE1, 0, 34] + Array("Exif\0\0MM\0*".utf8)
            + [0, 0, 0, 8, 0, 1, 1, 0x12, 0, 3, 0, 0, 0, 1, 0, UInt8(orientation), 0, 0, 0, 0, 0, 0]
        return prefix(2) + Data(exif) + dropFirst(2)
    }

    /// The longest side in a JPEG's own header, or nil.
    var jpegLongestSide: Int? {
        let bytes = [UInt8](self)
        var offset = 2
        while offset + 9 <= bytes.count, bytes[offset] == 0xFF {
            let marker = bytes[offset + 1]
            func number(_ at: Int) -> Int { Int(bytes[at]) << 8 | Int(bytes[at + 1]) }
            if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker) {
                return Swift.max(number(offset + 5), number(offset + 7))
            }
            offset += 2 + number(offset + 2)
        }
        return nil
    }
}

extension CameraFile {
    static let rawExtensions: Set<String> = ["RAF", "NEF", "RW2", "RAW"]

    /// AVCHD (MTS) is left out, since Apple Photos can't open it.
    static let videoExtensions: Set<String> = ["MOV", "MP4", "M4V"]

    func checkStart(_ data: Data) throws {
        let isRight = switch kind {
        case .jpeg: data.isJPEG
        case .raw: data.isRAW
        case .video: data.isVideo
        }
        guard isRight else { throw CameraError.incomplete(name) }
    }

    /// Where to save the file. Names come from the camera, so only safe characters are kept.
    func destination(in folder: URL) -> URL {
        let safe = name.map { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) ? $0 : "_" }
        // The GX8 calls photos shot without a JPEG .RAW, but they are normal RW2 files.
        let text = String(safe).replacing(/(?i)\.raw$/, with: ".RW2")
        return folder.appending(path: text.isEmpty ? "photo" : text)
    }
}
