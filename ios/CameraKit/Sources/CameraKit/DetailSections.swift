import Foundation

extension ShotDetails {
    /// A titled group of details, for showing everything the file says.
    public struct Section: Equatable, Sendable, Identifiable {
        public struct Row: Equatable, Sendable, Identifiable {
            public let name: String
            public let value: String
            public var id: String { name }
        }

        public let title: String
        public private(set) var rows: [Row] = []
        public var id: String { title }

        init(_ title: String) { self.title = title }

        /// Leaves out what the file doesn't say.
        mutating func add(_ name: String, _ value: String?) {
            if let value, !value.isEmpty { rows.append(Row(name: name, value: value)) }
        }
    }

    static func short(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...1))) }
    static func stops(_ value: Double) -> String { (value >= 0.05 ? "+" : "") + short(value) + " EV" }

    // The numbers and their meanings come from the EXIF standard.
    static let programs = [
        1: "Manual", 2: "Program", 3: "Aperture priority", 4: "Shutter priority", 5: "Creative", 6: "Action",
        7: "Portrait", 8: "Landscape",
    ]
    static let meterings = [1: "Average", 2: "Center-weighted", 3: "Spot", 4: "Multi-spot", 5: "Multi", 6: "Partial"]
    static let lights = [
        1: "Daylight", 2: "Fluorescent", 3: "Tungsten", 4: "Flash", 9: "Fine weather", 10: "Cloudy", 11: "Shade",
        12: "Daylight fluorescent", 13: "Day white fluorescent", 14: "Cool white fluorescent", 15: "White fluorescent",
    ]
    static let scenes = [1: "Landscape", 2: "Portrait", 3: "Night"]
    static let distances = [1: "Macro", 2: "Close range", 3: "Distant"]
    static let contrasts = [0: "Normal", 1: "Soft", 2: "Hard"]
    static let saturations = [0: "Normal", 1: "Low", 2: "High"]

    static func flash(_ value: Int) -> String {
        if value & 32 != 0 { return "None on this camera" }
        var text = value & 1 != 0 ? "Fired" : "Did not fire"
        if value >> 3 & 3 == 3 { text += ", auto" }
        if value & 64 != 0 { text += ", red-eye reduction" }
        return text
    }

    /// Degrees, minutes and seconds as one number, negative in the south and west.
    static func degrees(_ value: TIFFReader.Entry?, _ side: TIFFReader.Entry?, in file: TIFFReader) -> Double? {
        guard let value, let side = side.flatMap(file.text), let whole = file.fraction(value) else { return nil }
        let minutes = file.fraction(value, 1) ?? 0
        let seconds = file.fraction(value, 2) ?? 0
        let total = whole + minutes / 60 + seconds / 3600
        return ["S", "W"].contains(side) ? -total : total
    }
}

/// What each maker writes in its own part of the file, which no standard describes.
/// The numbers come from ExifTool's published tag tables, checked on real X30 and D5300 photos.
struct MakerNotes {
    private(set) var style: (name: String, value: String)?
    private(set) var dynamicRange: String?
    private(set) var whiteBalance: String?
    private(set) var focus: String?
    private(set) var quality: String?
    private(set) var shutter: String?
    private(set) var stabilization: String?
    private(set) var shutterCount: Int?
    private(set) var lens: String?

    init(_ entry: TIFFReader.Entry?, in file: TIFFReader) {
        guard let entry else { return }
        let data = file.data(entry)
        if data.starts(with: Array("FUJIFILM".utf8)) {
            readFujifilm(TIFFReader(littleEndian: data))
        } else if data.starts(with: Array("Nikon\0".utf8)), let notes = TIFFReader(data.dropFirst(10)) {
            readNikon(notes)
        } else if data.starts(with: Array("Panasonic".utf8)) {
            readPanasonic(file.entries(at: entry.offset + 12), in: file)
        }
    }

    private static let films = [
        0x000: "Provia / Standard", 0x100: "Studio Portrait", 0x120: "Astia / Soft", 0x200: "Velvia / Vivid",
        0x400: "Velvia / Vivid", 0x500: "Pro Neg. Std", 0x501: "Pro Neg. Hi", 0x600: "Classic Chrome",
        0x700: "Eterna / Cinema", 0x800: "Classic Neg.", 0x900: "Eterna Bleach Bypass", 0xA00: "Nostalgic Neg.",
        0xB00: "Reala Ace",
    ]
    private static let blackAndWhite = [
        0x300: "Monochrome", 0x301: "Monochrome + red filter", 0x302: "Monochrome + yellow filter",
        0x303: "Monochrome + green filter", 0x310: "Sepia", 0x500: "Acros", 0x501: "Acros + red filter",
        0x502: "Acros + yellow filter", 0x503: "Acros + green filter",
    ]
    private static let fujifilmBalances = [
        0x000: "Auto", 0x100: "Daylight", 0x200: "Cloudy", 0x300: "Daylight fluorescent",
        0x301: "Day white fluorescent", 0x302: "White fluorescent", 0x400: "Incandescent", 0x500: "Flash",
        0x600: "Underwater", 0xF00: "Custom", 0xFF0: "Kelvin",
    ]

    private mutating func readFujifilm(_ notes: TIFFReader) {
        let tags = notes.entries(at: notes.number(8, 4))
        func value(_ tag: Int) -> Int? { tags[tag].flatMap(notes.integer) }
        let film = value(0x1003).flatMap { Self.blackAndWhite[$0] } ?? value(0x1401).flatMap { Self.films[$0] }
        style = film.map { ("Film simulation", $0) }
        dynamicRange = (value(0x1403) ?? value(0x140B)).map { "DR\($0)" }
        whiteBalance = value(0x1002).flatMap { Self.fujifilmBalances[$0] }
        focus = value(0x1021).flatMap { [0: "Auto", 1: "Manual"][$0] }
        if value(0x1020) == 1 { focus = (focus.map { $0 + ", " } ?? "") + "macro" }
        quality = tags[0x1000].flatMap(notes.text)?.capitalized
        shutter = value(0x1050).flatMap { [0: "Mechanical", 1: "Electronic"][$0] }
    }

    private mutating func readNikon(_ notes: TIFFReader) {
        let tags = notes.entries(at: notes.number(4, 4))
        whiteBalance = tags[0x05].flatMap(notes.text)?.capitalized
        focus = tags[0x07].flatMap(notes.text)
        quality = tags[0x04].flatMap(notes.text).map { $0 == "RAW" ? $0 : $0.capitalized }
        shutterCount = tags[0xA7].flatMap(notes.integer)
        // A version of four characters, then the name of the Picture Control.
        let control = tags[0x23].map { notes.data($0).dropFirst(4).prefix(20).prefix { $0 != 0 } }
        let name = control.map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespaces).capitalized }
        if let name, !name.isEmpty { style = ("Picture Control", name) }
        if let reduction = tags[0x1F].map({ Array(notes.data($0)) }), reduction.count > 4 {
            stabilization = [1: "On", 2: "Off"][reduction[4]]
        }
    }

    private mutating func readPanasonic(_ tags: [Int: TIFFReader.Entry], in file: TIFFReader) {
        func value(_ tag: Int) -> Int? { tags[tag].flatMap(file.integer) }
        whiteBalance = value(0x03).flatMap {
            [1: "Auto", 2: "Daylight", 3: "Cloudy", 4: "Incandescent", 5: "Manual", 8: "Flash", 12: "Shade"][$0]
        }
        focus = value(0x07).flatMap { [1: "Auto", 2: "Manual", 5: "AF-C", 6: "AF-S"][$0] }
        shutter = value(0x9F).flatMap { [0: "Mechanical", 1: "Electronic"][$0] }
        lens = tags[0x51].flatMap(file.text)
    }
}
