import CoreImage
import Foundation

/// The JPEG that most cameras put inside a RAW file, with their own colors.
struct EmbeddedJPEG {
    let offset: Int
    let length: Int
    /// Whether it has every pixel of the photo, and isn't only for previews.
    let isFull: Bool

    typealias Read = (_ offset: Int, _ length: Int) async throws -> Data

    /// Looks where the common RAW formats keep it, and reads only a few small parts of the file.
    static func find(
        in head: Data, isolation: isolated (any Actor)? = #isolation, read: Read
    ) async throws -> EmbeddedJPEG? {
        var places: [(offset: Int, length: Int)] = []
        var widest = 0
        if head.starts(with: Array("FUJIFILMCCD-RAW".utf8)) {
            let bytes = [UInt8](head.dropFirst(84).prefix(8)).map(Int.init)
            guard bytes.count == 8 else { return nil }
            places = [(bytes[0..<4].reduce(0) { $0 << 8 | $1 }, bytes[4..<8].reduce(0) { $0 << 8 | $1 })]
        } else if let file = TIFFReader(head) {
            let main = file.entries(at: file.number(4, 4))
            // Panasonic
            if let whole = main[0x2E], whole.count > 4 { places.append((whole.offset, whole.count)) }
            for start in main[0x14A].map(file.integers) ?? [] {
                // Far into the file on Nikons, after the notes.
                let part = try await read(start, 2048)
                guard let table = TIFFReader(part, isLittle: file.isLittle)?.entries(at: 0) else { continue }
                widest = max(widest, table[0x100]?.inline ?? 0)
                if let place = table[0x201], let length = table[0x202] { places.append((place.inline, length.inline)) }
            }
            if let place = main[0x201].flatMap(file.integer), let length = main[0x202].flatMap(file.integer) {
                places.append((place, length))
            }
            // Canon stores it as the main picture, with JPEG compression.
            if main[0x103].flatMap(file.integer) == 6, let place = main[0x111], let length = main[0x117],
                place.count == 1, let start = file.integer(place), let size = file.integer(length) {
                places.append((start, size))
            }
        }
        for place in places.sorted(by: { $0.length > $1.length }) where place.offset > 0 && place.length > 1000 {
            let start = try await read(place.offset, min(place.length, 65536))
            guard start.isJPEG, let side = start.jpegLongestSide else { continue }
            let isFull = widest > 0 ? side * 10 >= widest * 9 : side >= 3000
            return EmbeddedJPEG(offset: place.offset, length: place.length, isFull: isFull)
        }
        return nil
    }
}

/// Saves a JPEG of a photo that was only shot in RAW: the one inside the file when it has every
/// pixel, or one converted here. Converting needs the whole file, which `original` provides.
func makeJPEG(
    _ file: CameraFile, to folder: URL, progress: ProgressHandler, isolation: isolated (any Actor)? = #isolation,
    read: EmbeddedJPEG.Read, original: (URL) async throws -> URL
) async throws -> DownloadedFile {
    let head = try await read(0, beginningLength)
    var found: EmbeddedJPEG?
    do { found = try await EmbeddedJPEG.find(in: head, read: read) } catch CameraError.refused {}
    let url = file.destination(in: folder)
    if let found, found.isFull {
        let data = try await fetch(found, named: file.name, progress: progress, read: read)
        try data.taggedLike(raw: head).write(to: url)
        return DownloadedFile(url: url, isReduced: false)
    }
    let parts = folder.appending(path: "raw")
    try FileManager.default.createDirectory(at: parts, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: parts) }
    let raw = try await original(parts)
    if let converted = convertedJPEG(of: raw) {
        // The conversion already turned it upright.
        try converted.taggedLike(raw: head, orientation: 1).write(to: url)
        return DownloadedFile(url: url, isReduced: false)
    }
    guard let found else { throw CameraError.noJPEG(file.name) }
    let handle = try FileHandle(forReadingFrom: raw)
    defer { try? handle.close() }
    try handle.seek(toOffset: UInt64(found.offset))
    let data = try handle.read(upToCount: found.length) ?? Data()
    guard data.count == found.length, data.isJPEG else { throw CameraError.incomplete(file.name) }
    try data.taggedLike(raw: head).write(to: url)
    return DownloadedFile(url: url, isReduced: true)
}

private func fetch(
    _ found: EmbeddedJPEG, named name: String, progress: ProgressHandler,
    isolation: isolated (any Actor)? = #isolation, read: EmbeddedJPEG.Read
) async throws -> Data {
    var data = Data()
    while data.count < found.length {
        try Task.checkCancellation()
        let part = try await read(found.offset + data.count, min(PTP.chunk, found.length - data.count))
        if part.isEmpty { break }
        data += part
        progress(Received(done: data.count, total: found.length))
    }
    guard data.count == found.length, data.isJPEG else { throw CameraError.incomplete(name) }
    return data
}

/// Nil when iOS doesn't know this camera's RAW files.
private func convertedJPEG(of raw: URL) -> Data? {
    guard let image = CIRAWFilter(imageURL: raw)?.outputImage, !image.extent.isEmpty, !image.extent.isInfinite,
        let space = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }
    let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
    return CIContext().jpegRepresentation(of: image.settingProperties([:]), colorSpace: space, options: [quality: 0.92])
}

extension Data {
    /// Adds how and when the photo was taken, which the JPEG inside a RAW file doesn't say.
    func taggedLike(raw head: Data, orientation: Int? = nil) -> Data {
        guard isJPEG, exifOrientation == nil, let exif = TIFFReader(head)?.portableEXIF(orientation: orientation),
            exif.count < 65000
        else { return self }
        let length = exif.count + 8
        return prefix(2) + Data([0xFF, 0xE1, UInt8(length >> 8), UInt8(length & 0xFF)]) + Data("Exif\0\0".utf8) + exif
            + dropFirst(2)
    }
}

extension TIFFReader {
    private struct Tag {
        let id: Int
        let type: Int
        let count: Int
        var value: Data
    }

    /// The details of a RAW file, without the tables that only make sense inside it.
    fileprivate func portableEXIF(orientation: Int?) -> Data? {
        let main = entries(at: number(4, 4))
        guard let start = main[0x8769].flatMap(integer) else { return nil }
        let photo = entries(at: start)
        // Make, model, orientation, software, date, artist and copyright.
        var first = copies(of: main) { [0x10F, 0x110, 0x112, 0x131, 0x132, 0x13B, 0x8298].contains($0) }
        if let orientation {
            first.removeAll { $0.id == 0x112 }
            first.append(Tag(id: 0x112, type: 3, count: 1, value: bytes(orientation, 2)))
        }
        // The maker's notes can be larger than a JPEG has room for.
        var second = copies(of: photo) { ![0x927C, 0xA005].contains($0) }
        if photo[0xA432] == nil, let notes = photo[0x927C].map(data), notes.starts(with: Array("Nikon\0".utf8)),
            let inner = TIFFReader(notes.dropFirst(10)), inner.isLittle == isLittle,
            let lens = inner.entries(at: inner.number(4, 4))[0x84], let value = inner.value(of: lens) {
            second.append(Tag(id: 0xA432, type: lens.type, count: lens.count, value: value))
        }
        first.append(Tag(id: 0x8769, type: 4, count: 1, value: bytes(0, 4)))
        let next = 8 + table(first, at: 8).count
        first[first.count - 1].value = bytes(next, 4)
        return Data((isLittle ? "II" : "MM").utf8) + bytes(42, 2) + bytes(8, 4) + table(first, at: 8) + table(second, at: next)
    }

    private func copies(of table: [Int: Entry], where isWanted: (Int) -> Bool) -> [Tag] {
        table.compactMap { id, entry in
            guard isWanted(id), let value = value(of: entry) else { return nil }
            return Tag(id: id, type: entry.type, count: entry.count, value: value)
        }
    }

    private func table(_ tags: [Tag], at start: Int) -> Data {
        var list = bytes(tags.count, 2)
        var rest = Data()
        for tag in tags.sorted(by: { $0.id < $1.id }) {
            list += bytes(tag.id, 2) + bytes(tag.type, 2) + bytes(tag.count, 4)
            if tag.value.count <= 4 {
                list += tag.value + Data(count: 4 - tag.value.count)
            } else {
                list += bytes(start + 2 + 12 * tags.count + 4 + rest.count, 4)
                rest += tag.value
                if rest.count % 2 == 1 { rest.append(0) }
            }
        }
        return list + bytes(0, 4) + rest
    }

    private func bytes(_ value: Int, _ size: Int) -> Data {
        let big = (0..<size).reversed().map { UInt8(value >> (8 * $0) & 0xFF) }
        return Data(isLittle ? big.reversed() : big)
    }
}
