/// Holds a slider at its usual value for a short way, so that it's easy to hit. All other values can still be reached.
public struct Magnet: Sendable {
    let range: ClosedRange<Double>
    let usual: Double
    /// To each side.
    private var reach: Double { 0.03 * (range.upperBound - range.lowerBound) }

    public init(range: ClosedRange<Double>, usual: Double) {
        (self.range, self.usual) = (range, usual)
    }

    /// The value for a place on the slider.
    public func value(at place: Double) -> Double {
        let way = place - usual
        guard abs(way) > reach else { return usual }
        let end = limit(way)
        return usual + (way - (way < 0 ? -reach : reach)) * end / (end - reach)
    }

    /// The other way round, for where the knob goes.
    public func place(of value: Double) -> Double {
        let way = value - usual
        guard way != 0 else { return usual }
        let end = limit(way)
        return usual + way * (end - reach) / end + (way < 0 ? -reach : reach)
    }

    /// How far the slider goes on that side.
    private func limit(_ way: Double) -> Double { way < 0 ? usual - range.lowerBound : range.upperBound - usual }
}
