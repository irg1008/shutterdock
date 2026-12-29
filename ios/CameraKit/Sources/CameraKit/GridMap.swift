import CoreGraphics

/// Where every photo of a grid is, worked out instead of guessed, also for the ones that were never on screen.
public struct GridMap: Equatable, Sendable {
    public struct Place: Hashable, Sendable {
        public let group: Int
        public let item: Int

        public init(group: Int, item: Int) { (self.group, self.item) = (group, item) }
    }

    public static let gap = 2.0
    public let counts: [Int]
    public let columns: Int
    public let width: Double
    /// The height of the title above each group. Zero without titles.
    public let title: Double
    /// Where each group starts, with its title.
    public let starts: [Double]
    public let height: Double

    public init(counts: [Int], columns: Int, width: Double, title: Double) {
        (self.counts, self.columns, self.width, self.title) = (counts, columns, width, title)
        let step = Self.cell(width, Double(columns)) + Self.gap
        var starts: [Double] = []
        var y = 0.0
        for count in counts {
            starts.append(y)
            y += title + Double((count + columns - 1) / columns) * step
        }
        (self.starts, height) = (starts, y)
    }

    public func with(columns: Int) -> GridMap { GridMap(counts: counts, columns: columns, width: width, title: title) }

    /// The side of a photo. Halfway a pinch, the number in a row isn't whole.
    public static func cell(_ width: Double, _ columns: Double) -> Double { max(0, (width - (columns - 1) * gap) / columns) }
    public var cell: Double { Self.cell(width, Double(columns)) }
    private var step: Double { cell + Self.gap }

    public func frame(of place: Place) -> CGRect { frame(group: place.group, row: place.item / columns, column: place.item % columns) }

    /// The column can also be one beside the grid.
    public func frame(group: Int, row: Int, column: Int) -> CGRect {
        CGRect(x: Double(column) * step, y: starts[group] + title + Double(row) * step, width: cell, height: cell)
    }

    /// The groups with something between two heights.
    public func groups(from top: Double, to bottom: Double) -> Range<Int> {
        guard bottom >= top, let first = lastGroup(at: max(0, top)), let last = lastGroup(at: max(0, bottom)) else { return 0..<0 }
        return first..<last + 1
    }

    /// The rows of a group between two heights.
    public func rows(of group: Int, from top: Double, to bottom: Double) -> Range<Int> {
        let count = (counts[group] + columns - 1) / columns
        let start = starts[group] + title
        let first = min(count, max(0, Int(((top - start) / step).rounded(.down))))
        return first..<max(first, min(count, Int(((bottom - start) / step).rounded(.down)) + 1))
    }

    public func places(from top: Double, to bottom: Double) -> [Place] {
        guard cell > 0 else { return [] }
        return groups(from: top, to: bottom).flatMap { group in
            let rows = rows(of: group, from: top, to: bottom)
            return (rows.lowerBound * columns..<max(rows.lowerBound * columns, min(counts[group], rows.upperBound * columns)))
                .map { Place(group: group, item: $0) }
        }
    }

    /// The photo there, or the closest one of the same group.
    public func nearest(to point: CGPoint) -> Place? {
        guard cell > 0, let group = lastGroup(at: max(0, point.y)), counts[group] > 0 else { return nil }
        let row = max(0, Int(((point.y - starts[group] - title) / step).rounded(.down)))
        let column = min(columns - 1, max(0, Int((point.x / step).rounded(.down))))
        return Place(group: group, item: min(counts[group] - 1, row * columns + column))
    }

    /// Whether most of a group's title is above this height.
    public func hasTitle(of group: Int, above y: Double) -> Bool { starts[group] + title / 2 < y }

    /// Nil on a title or an empty spot.
    public func photo(at point: CGPoint) -> Place? {
        nearest(to: point).flatMap { frame(of: $0).insetBy(dx: -Self.gap, dy: -Self.gap).contains(point) ? $0 : nil }
    }

    private func lastGroup(at y: Double) -> Int? {
        var (low, high) = (0, starts.count)
        while low < high {
            let middle = (low + high) / 2
            if starts[middle] <= y { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? low - 1 : nil
    }
}

/// Goes from one number of photos in a row to the next. Both grids have the photo between the fingers at the same spot and
/// size, so one can fade into the other without anything jumping.
public struct GridPinch: Equatable, Sendable {
    /// Where the pinched photo ends up on screen, and how far the list is scrolled then, for each number in a row.
    public struct Stop: Equatable, Sendable {
        public let offset: Double
        public let center: CGPoint
    }

    public struct Screen: Sendable {
        /// How far the list is scrolled.
        public var offset: Double
        public var height: Double
        /// The bars above and below.
        public var top: Double
        public var bottom: Double
        /// Where the grid starts in the list, and how much is below it.
        public var gridTop: Double
        public var rest: Double

        public init(offset: Double, height: Double, top: Double, bottom: Double, gridTop: Double, rest: Double) {
            (self.offset, self.height, self.top, self.bottom, self.gridTop, self.rest) = (offset, height, top, bottom, gridTop, rest)
        }
    }

    public let maps: [Int: GridMap]
    public let stops: [Int: Stop]
    public let place: GridMap.Place
    public let choices: ClosedRange<Int>

    public init(_ map: GridMap, at place: GridMap.Place, on screen: Screen, choices: ClosedRange<Int>) {
        (self.place, self.choices) = (place, choices)
        let before = map.frame(of: place).midY
        // With other things above the grid on screen, those stay where they are.
        let isAtTop = screen.offset + screen.top <= screen.gridTop
        var (maps, stops) = ([Int: GridMap](), [Int: Stop]())
        for columns in choices {
            let next = map.with(columns: columns)
            let frame = next.frame(of: place)
            let end = max(-screen.top, screen.gridTop + next.height + screen.rest + screen.bottom - screen.height)
            var offset = screen.offset
            if columns != map.columns {
                if !isAtTop { offset = max(screen.gridTop - screen.top, offset + frame.midY - before) }
                offset = min(offset, end)
            }
            maps[columns] = next
            stops[columns] = Stop(offset: offset, center: CGPoint(x: frame.midX, y: screen.gridTop + frame.midY - offset))
        }
        (self.maps, self.stops) = (maps, stops)
    }

    /// Gives way a little past the ends.
    public func fitting(_ wanted: Double) -> Double {
        let (least, most) = (Double(choices.lowerBound), Double(choices.upperBound))
        return wanted < least ? least - (least - wanted) * 0.3 : wanted > most ? most + min(0.4, (wanted - most) * 0.15) : wanted
    }

    /// The two grids to show for a number that isn't whole, and how much the second covers the first.
    public func grids(at fitting: Double) -> (first: Int, second: Int?, cover: Double) {
        let first = min(max(Int(fitting.rounded(.down)), choices.lowerBound), choices.upperBound)
        let part = fitting - Double(first)
        guard part > 0, first < choices.upperBound else { return (first, nil, 0) }
        let eased = min(1, max(0, (part - 0.15) / 0.7))
        return (first, first + 1, eased * eased * (3 - 2 * eased))
    }

    /// Where the pinched photo is then.
    public func center(at fitting: Double) -> CGPoint {
        let (first, second, _) = grids(at: fitting)
        guard let from = stops[first]?.center else { return .zero }
        guard let second, let to = stops[second]?.center else { return from }
        let part = fitting - Double(first)
        return CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
    }

    /// How much one of the grids is scaled then.
    public func scale(of columns: Int, at fitting: Double) -> Double {
        guard let map = maps[columns], map.cell > 0 else { return 1 }
        return GridMap.cell(map.width, fitting) / map.cell
    }
}
