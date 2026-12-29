import Foundation
import Synchronization

/// How long the camera took for its last requests, to find out what makes one slow.
/// Holds sizes and times only, no photos and no names.
public final class Timings: Sendable {
    public static let shared = Timings()

    private struct State {
        var lines: [String] = []
        let start = ContinuousClock.now
    }

    private let state = Mutex(State())

    public var text: String { state.withLock { $0.lines.joined(separator: "\n") } }

    func add(_ name: String, bytes: Int, since start: ContinuousClock.Instant) {
        let now = ContinuousClock.now
        state.withLock { state in
            let times = [state.start.duration(to: start), start.duration(to: now)].map {
                String(format: "%.2f", $0 / .seconds(1))
            }
            state.lines.append("at \(times[0]) s: \(name), \(bytes) bytes in \(times[1]) s")
            if state.lines.count > 500 { state.lines.removeFirst(100) }
        }
    }
}
