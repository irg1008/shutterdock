import Foundation

/// One effect of the lens, with settings of its own.
public struct LensLayer: Codable, Equatable, Identifiable, Sendable {
    public enum Group: String, CaseIterable, Identifiable, Sendable {
        case sun = "Sunlight", flare = "Flares", streaks = "Streaks", air = "Weather and bokeh", edges = "Edges"

        public var id: String { rawValue }
        public var kinds: [Kind] { Kind.allCases.filter { $0.group == self } }
    }

    /// The names are saved with the photo, so they can't change.
    public enum Kind: String, Codable, CaseIterable, Identifiable, Sendable {
        case rays, beams, shafts, sunstar
        case flare, cinema, halo, glow, ghosts, prism
        case streaks, lines, cross
        case fog, bokeh, snow, rain, dust
        case swirl, softEdges, fringe

        public var id: String { rawValue }

        public var group: Group {
            switch self {
            case .rays, .beams, .shafts, .sunstar: .sun
            case .flare, .cinema, .halo, .glow, .ghosts, .prism: .flare
            case .streaks, .lines, .cross: .streaks
            case .fog, .bokeh, .snow, .rain, .dust: .air
            case .swirl, .softEdges, .fringe: .edges
            }
        }

        public var name: String {
            switch self {
            case .rays: "Sun rays"
            case .beams: "Beams"
            case .shafts: "Window light"
            case .sunstar: "Sunstar"
            case .flare: "Flare"
            case .cinema: "Cinema"
            case .halo: "Halo"
            case .glow: "Glow"
            case .ghosts: "Ghosts"
            case .prism: "Prism"
            case .streaks: "Streaks"
            case .lines: "Lines"
            case .cross: "Star filter"
            case .fog: "Fog"
            case .bokeh: "Bokeh"
            case .snow: "Snow"
            case .rain: "Rain"
            case .dust: "Dust"
            case .swirl: "Swirl"
            case .softEdges: "Soft edges"
            case .fringe: "Color edges"
            }
        }

        /// Adds light. The others change the photo itself.
        public var isLight: Bool { group != .edges }

        /// Has a place that can be moved. Streaks and the star filter don't, since they start at the bright lights of the photo.
        public var hasPlace: Bool { group == .sun || group == .flare || group == .edges || [.lines, .fog].contains(self) }

        /// Covers the whole photo, so moving it brings in more from the other side.
        public var drifts: Bool { [.bokeh, .snow, .rain, .dust].contains(self) }

        /// Has parts that lie anywhere, so they can be mixed again.
        public var canShuffle: Bool {
            switch self {
            case .beams, .shafts, .ghosts, .lines, .fog, .bokeh, .snow, .rain, .dust: true
            default: false
            }
        }

        public var controls: [Control] {
            // The size of a swirl and of soft edges is that of the part they leave alone.
            guard isLight else { return self == .fringe ? [.strength] : [.strength, .size] }
            let turns: Set<Kind> = [.beams, .shafts, .sunstar, .cinema, .prism, .streaks, .lines, .cross, .rain]
            return Control.allCases.filter { $0 != .turn || turns.contains(self) }
        }
    }

    public enum Control: String, CaseIterable, Identifiable, Sendable {
        case strength = "Strength", size = "Size", turn = "Turn", softness = "Soft", color = "Color"

        public var id: String { rawValue }
    }

    public let id: UUID
    public let kind: Kind
    public var isHidden = false
    /// From 0 to 1, as are size and softness.
    public var strength = 0.6
    public var size = 0.5
    /// In degrees, to the left.
    public var turn = 0.0
    public var softness = 0.0
    /// Red, green and blue from 0 to 1. Nil keeps the effect's own colors.
    public var tint: [Double]?
    /// From 0 to 1 across the part of the photo that is kept, and beyond that outside of it. Right and up are positive.
    public var x = 0.7
    public var y = 0.85
    /// Only of the edges. Until they're moved they have no place of their own and lie around the middle of the part that is kept.
    var isMoved: Bool?
    /// Decides where the parts lie.
    public var seed = 1

    /// How far outside the photo the light can go.
    public static let reach = -1.0...2.0

    public init(_ kind: Kind) {
        id = UUID()
        self.kind = kind
        if kind == .fog { (x, y) = (0.5, 0.3) }
        if kind.drifts { (x, y) = (0.5, 0.5) }
    }

    var isInTheMiddle: Bool { kind.group == .edges && isMoved != true }

    /// By shares of the photo, to the right and up.
    public mutating func move(_ right: Double, _ up: Double) {
        if kind.drifts {
            func around(_ place: Double) -> Double { place - place.rounded(.down) }
            (x, y) = (around(x + right), around(y + up))
        } else if kind.hasPlace {
            func within(_ place: Double) -> Double { min(Self.reach.upperBound, max(Self.reach.lowerBound, place)) }
            (x, y) = (within(x + right), within(y + up))
        }
    }

    /// Twice as large for 2.
    public mutating func grow(by factor: Double) {
        guard factor > 0, kind.controls.contains(.size) else { return }
        size = min(1, max(0, size + log(factor) / log(3) / 2))
    }

    /// In degrees to the left. It goes all the way around.
    public mutating func turn(by degrees: Double) {
        guard kind.controls.contains(.turn) else { return }
        turn += degrees
        if turn > 180 { turn -= 360 } else if turn < -180 { turn += 360 }
    }

    /// The same settings as a layer of its own.
    public func copy() -> LensLayer {
        var copy = LensLayer(kind)
        (copy.strength, copy.size, copy.turn, copy.softness, copy.tint) = (strength, size, turn, softness, tint)
        (copy.x, copy.y, copy.isMoved, copy.seed) = (x, y, isMoved, seed + 1)
        return copy
    }

    public var isOn: Bool { !isHidden && strength > 0 }

    /// From a third of the usual size to three times that.
    var scale: Double { pow(3, 2 * size - 1) }
}

extension Lens {
    /// More would be slow to draw, and nobody could tell them apart.
    public static let mostLayers = 10

    /// One number of one layer, for a slider. Color isn't a number.
    public subscript(layer: UUID, control: LensLayer.Control) -> Double {
        get {
            guard let layer = layers.first(where: { $0.id == layer }) else { return 0 }
            return switch control {
            case .strength: layer.strength
            case .size: layer.size
            case .turn: layer.turn
            case .softness: layer.softness
            case .color: 0
            }
        }
        set {
            guard let index = layers.firstIndex(where: { $0.id == layer }) else { return }
            switch control {
            case .strength: layers[index].strength = newValue
            case .size: layers[index].size = newValue
            case .turn: layers[index].turn = newValue
            case .softness: layers[index].softness = newValue
            case .color: break
            }
        }
    }
}
