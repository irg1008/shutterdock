/// Choosing photos by dragging over them: all between the first and the last one, in the order shown.
public struct DragSelection {
    private let first: String
    private let before: Set<String>

    public init(from first: String, selected: Set<String>) {
        self.first = first
        before = selected
    }

    /// Going back lets go of the photos on the way. Starting on a chosen photo lets go of photos instead of choosing them.
    /// Nil when one of the two isn't shown anymore.
    public func selection(to last: String, in order: [String]) -> Set<String>? {
        guard let start = order.firstIndex(of: first), let end = order.firstIndex(of: last) else { return nil }
        let range = order[min(start, end)...max(start, end)]
        return before.contains(first) ? before.subtracting(range) : before.union(range)
    }
}
