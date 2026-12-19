/// Stable iPhone destinations. Optional features live inside More so the order
/// and navigation stacks stay the same when preferences change.
enum MainTab: Int, CaseIterable {
    case today, trends, coach, sleep, more

    /// The coach is a button in the bar that opens over the app, so swipes pass it by.
    func adjacent(forward: Bool) -> MainTab {
        let tabs = Self.allCases.filter { $0 != .coach }
        guard let index = tabs.firstIndex(of: self) else { return .today }
        let next = index + (forward ? 1 : -1)
        return tabs.indices.contains(next) ? tabs[next] : self
    }
}
