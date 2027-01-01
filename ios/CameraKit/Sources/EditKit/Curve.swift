import Foundation

/// A line that says how bright every brightness becomes, drawn through a few points.
public struct Curve: Codable, Equatable, Sendable {
    /// Both go from 0, black, to 1, white.
    public struct Point: Codable, Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(_ x: Double, _ y: Double) { (self.x, self.y) = (x, y) }
    }

    public static let mostPoints = 10
    private static let gap = 0.02

    /// From dark to bright. There are always at least two.
    public private(set) var points = [Point(0, 0), Point(1, 1)]

    public init() {}

    /// From dark to bright.
    init(_ points: (Double, Double)...) { self.points = points.map { Point($0.0, $0.1) } }

    /// Adds a point on the line. Returns its place, or nil when there is no room for it.
    public mutating func add(at x: Double) -> Int? {
        guard points.count < Self.mostPoints, points.allSatisfy({ abs($0.x - x) >= Self.gap }), (0...1).contains(x) else { return nil }
        let index = points.firstIndex { $0.x > x } ?? points.count
        // Outside the first and last point, the line is flat.
        points.insert(Point(x, value(at: x)), at: index)
        return index
    }

    /// Points never pass each other.
    public mutating func move(_ index: Int, to point: Point) {
        guard points.indices.contains(index) else { return }
        let lowest = index > 0 ? points[index - 1].x + Self.gap : 0
        let highest = index < points.count - 1 ? points[index + 1].x - Self.gap : 1
        points[index] = Point(min(max(point.x, lowest), max(lowest, highest)), min(1, max(0, point.y)))
    }

    /// The ends stay.
    public func canRemove(_ index: Int) -> Bool { index > 0 && index < points.count - 1 }

    public mutating func remove(_ index: Int) {
        if canRemove(index) { points.remove(at: index) }
    }

    /// Smooth, and never higher or lower than the points on both sides, as Fritsch and Carlson described it.
    private var slopes: [Double] {
        let steps = zip(points, points.dropFirst()).map { ($1.y - $0.y) / max($1.x - $0.x, 0.0001) }
        var slopes = [steps[0]] + zip(steps, steps.dropFirst()).map { $0 * $1 <= 0 ? 0 : ($0 + $1) / 2 } + [steps[steps.count - 1]]
        for (index, step) in steps.enumerated() {
            guard step != 0 else {
                (slopes[index], slopes[index + 1]) = (0, 0)
                continue
            }
            let length = hypot(slopes[index] / step, slopes[index + 1] / step)
            if length > 3 {
                slopes[index] *= 3 / length
                slopes[index + 1] *= 3 / length
            }
        }
        return slopes
    }

    public func value(at x: Double) -> Double { values(at: [x])[0] }

    public func values(at places: [Double]) -> [Double] {
        let slopes = self.slopes
        return places.map { x in
            guard x > points[0].x else { return points[0].y }
            guard let index = points.firstIndex(where: { $0.x >= x }) else { return points[points.count - 1].y }
            let (from, to) = (points[index - 1], points[index])
            let width = max(to.x - from.x, 0.0001)
            let t = (x - from.x) / width
            let (t2, t3) = (t * t, t * t * t)
            let y = (2 * t3 - 3 * t2 + 1) * from.y + (t3 - 2 * t2 + t) * width * slopes[index - 1]
                + (3 * t2 - 2 * t3) * to.y + (t3 - t2) * width * slopes[index]
            return min(1, max(0, y))
        }
    }
}

/// One curve for all light, and one for each color.
public struct Curves: Codable, Equatable, Sendable {
    public var all = Curve()
    public var red = Curve()
    public var green = Curve()
    public var blue = Curve()

    public init(all: Curve = Curve()) { self.all = all }

    /// Both kinds of curve in one table for each color. Nil when they change nothing.
    struct Tables: Sendable {
        private static let count = 512
        private let red: [Float]
        private let green: [Float]
        private let blue: [Float]

        init?(_ curves: Curves) {
            guard curves != Curves() else { return nil }
            let first = curves.all.values(at: (0..<Self.count).map { Double($0) / Double(Self.count - 1) })
            red = curves.red.values(at: first).map(Float.init)
            green = curves.green.values(at: first).map(Float.init)
            blue = curves.blue.values(at: first).map(Float.init)
        }

        func apply(_ color: SIMD3<Float>) -> SIMD3<Float> {
            SIMD3(Self.read(red, color.x), Self.read(green, color.y), Self.read(blue, color.z))
        }

        private static func read(_ table: [Float], _ value: Float) -> Float {
            let place = min(1, max(0, value)) * Float(count - 1)
            let index = min(count - 2, Int(place))
            return table[index] + (table[index + 1] - table[index]) * (place - Float(index))
        }
    }
}
