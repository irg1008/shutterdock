import Foundation

/// How a photo was taken, read from the start of its JPEG or RAW file.
public struct ShotDetails: Equatable, Sendable {
    public private(set) var camera: String?
    public private(set) var lens: String?
    /// In seconds.
    public private(set) var exposure: Double?
    public private(set) var aperture: Double?
    public private(set) var iso: Int?
    /// In millimetres.
    public private(set) var focalLength: Double?
    public private(set) var fullFrameFocalLength: Int?
    /// In stops.
    public private(set) var compensation: Double?

    /// Nil when the file says nothing about it.
    public init?(_ data: Data) {
        guard let file = TIFFReader(photo: data) else { return nil }
        let main = file.entries(at: file.number(4, 4))
        camera = Self.name(make: main[0x10F].flatMap(file.text), model: main[0x110].flatMap(file.text))
        if let start = main[0x8769].flatMap(file.integer) {
            let photo = file.entries(at: start)
            func positive(_ tag: Int) -> Double? { photo[tag].flatMap { file.fraction($0) }.flatMap { $0 > 0 ? $0 : nil } }
            exposure = positive(0x829A)
            aperture = positive(0x829D)
            iso = photo[0x8827].flatMap(file.integer)
            focalLength = positive(0x920A)
            fullFrameFocalLength = photo[0xA405].flatMap(file.integer).flatMap { $0 > 0 ? $0 : nil }
            compensation = photo[0x9204].flatMap { file.fraction($0) }
            lens = photo[0xA434].flatMap(file.text)
                ?? photo[0xA432].flatMap { Self.lens($0, in: file) }
                ?? photo[0x927C].flatMap { Self.nikonLens($0, in: file) }
        }
        if camera == nil, exposure == nil { return nil }
    }

    /// The line photographers look for first, such as 1/50 s, ƒ/7.1, ISO 8000, 32 mm.
    public var summary: [String] {
        [
            exposure.map(Self.time), aperture.map { "ƒ/\(Self.short($0))" }, iso.map { "ISO \($0)" },
            focalLength.map { "\(Self.short($0)) mm" },
        ].compactMap(\.self)
    }

    /// Everything that is known, each with its name.
    public var rows: [(name: String, value: String)] {
        let focal = focalLength.map { length in
            "\(Self.short(length)) mm" + (fullFrameFocalLength.map { " (\($0) mm in full frame)" } ?? "")
        }
        let stops = compensation.map { ($0 >= 0.05 ? "+" : "") + Self.short($0) + " EV" }
        let all: [(String, String?)] = [
            ("Camera", camera), ("Lens", lens), ("Shutter speed", exposure.map(Self.time)),
            ("Aperture", aperture.map { "ƒ/\(Self.short($0))" }), ("ISO", iso.map(String.init)),
            ("Focal length", focal), ("Exposure compensation", stops),
        ]
        return all.compactMap { name, value in value.map { (name, $0) } }
    }

    private static func short(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    private static func time(_ seconds: Double) -> String {
        seconds < 0.3 ? "1/\(Int((1 / seconds).rounded())) s" : "\(short(seconds)) s"
    }

    /// Makers write names like "NIKON CORPORATION" and "NIKON D5300".
    private static func name(make: String?, model: String?) -> String? {
        guard let model else { return nil }
        let words = model.uppercased().split { " -".contains($0) }.map(String.init)
        let known = CameraID.allCases.first { id in id.name.split(separator: " ").last.map { words.contains(String($0)) } ?? false }
        if let known { return known.name }
        guard let maker = make?.split(separator: " ").first else { return model }
        return model.lowercased().hasPrefix(maker.lowercased()) ? model : "\(maker.capitalized) \(model)"
    }

    /// Four numbers: shortest and longest length, then the widest aperture at each.
    private static func lens(_ entry: TIFFReader.Entry, in file: TIFFReader) -> String? {
        let numbers = (0..<4).map { file.fraction(entry, $0) ?? 0 }
        guard entry.count == 4, numbers[0] > 0, numbers[1] > 0 else { return nil }
        func range(_ low: Double, _ high: Double) -> String { low == high ? short(low) : "\(short(low))–\(short(high))" }
        let lengths = "\(range(numbers[0], numbers[1])) mm"
        return numbers[2] > 0 && numbers[3] > 0 ? "\(lengths) ƒ/\(range(numbers[2], numbers[3]))" : lengths
    }

    /// The D5300 only names its lens in Nikon's own part of the file, which is a small TIFF file itself.
    private static func nikonLens(_ entry: TIFFReader.Entry, in file: TIFFReader) -> String? {
        let part = file.data(entry)
        guard part.starts(with: Array("Nikon\0".utf8)), let notes = TIFFReader(part.dropFirst(10)) else { return nil }
        return notes.entries(at: notes.number(4, 4))[0x84].flatMap { lens($0, in: notes) }
    }
}

/// Reads the tables that hold EXIF details, and never past the end.
struct TIFFReader {
    struct Entry {
        let type: Int
        let count: Int
        let offset: Int
    }

    private static let sizes = [1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8]
    private let bytes: [UInt8]
    private let isLittle: Bool

    init?(_ data: Data) {
        bytes = [UInt8](data.prefix(65536))
        isLittle = bytes.starts(with: [0x49, 0x49])
        guard isLittle || bytes.starts(with: [0x4D, 0x4D]) else { return nil }
    }

    /// A RAW file is one itself, and a JPEG has one inside.
    init?(photo data: Data) {
        guard data.isJPEG else {
            self.init(data)
            return
        }
        guard let exif = data.prefix(65536).range(of: Data("Exif\0\0".utf8)) else { return nil }
        self.init(data[exif.upperBound...])
    }

    func number(_ offset: Int, _ size: Int) -> Int {
        guard offset >= 0, offset + size <= bytes.count else { return 0 }
        let part = bytes[offset..<offset + size]
        return (isLittle ? Array(part.reversed()) : Array(part)).reduce(0) { $0 << 8 | Int($1) }
    }

    func entries(at start: Int) -> [Int: Entry] {
        var found: [Int: Entry] = [:]
        for index in 0..<number(start, 2) {
            let place = start + 2 + 12 * index
            guard place + 12 <= bytes.count else { break }
            let (type, count) = (number(place + 2, 2), number(place + 4, 4))
            let fits = count * (Self.sizes[type] ?? 1) <= 4
            found[number(place, 2)] = Entry(type: type, count: count, offset: fits ? place + 8 : number(place + 8, 4))
        }
        return found
    }

    func integer(_ entry: Entry) -> Int? {
        guard [3, 4].contains(entry.type), entry.count > 0 else { return nil }
        return number(entry.offset, entry.type == 3 ? 2 : 4)
    }

    func fraction(_ entry: Entry, _ index: Int = 0) -> Double? {
        guard [5, 10].contains(entry.type), index < entry.count else { return nil }
        func part(_ offset: Int) -> Double {
            let value = number(offset, 4)
            return entry.type == 10 ? Double(Int32(truncatingIfNeeded: value)) : Double(value)
        }
        let bottom = part(entry.offset + 8 * index + 4)
        return bottom == 0 ? nil : part(entry.offset + 8 * index) / bottom
    }

    func data(_ entry: Entry) -> Data {
        guard entry.offset < bytes.count else { return Data() }
        return Data(bytes[entry.offset..<min(bytes.count, entry.offset + entry.count)])
    }

    func text(_ entry: Entry) -> String? {
        guard entry.type == 2 else { return nil }
        let text = String(decoding: data(entry).prefix { $0 != 0 }, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}
