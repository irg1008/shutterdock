extension Array where Element: Identifiable {
    /// What comes before the first item seen earlier, or nil when none of those are here.
    public func before(_ seen: Set<Element.ID>) -> ArraySlice<Element>? {
        firstIndex { seen.contains($0.id) }.map { self[..<$0] }
    }
}
