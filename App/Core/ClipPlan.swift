import Foundation

/// All cuts stay on the input media clock. Seconds are only used for display.
struct ClipPlan: RandomAccessCollection, Sendable {
    struct Part: Sendable {
        let number: Int
        let start: Int64
        let duration: Int64
        let timescale: Int32
        let totalTicks: Int64

        var fileName: String { String(format: "Tesham-HD-%03lld.mp4", Int64(number)) }

        /// A 5-second tail accounts for 5/65, not a third of a 65-second movie.
        func overallProgress(_ local: Double) -> Double {
            let fraction = local.isFinite ? Swift.min(1, Swift.max(0, local)) : 0
            return (Double(start) + Double(duration) * fraction) / Double(totalTicks)
        }
    }

    private let ticks: Int64
    private let timescale: Int32
    private let step: Int64

    init?(ticks: Int64, timescale: Int32) {
        guard ticks > 0, timescale > 0 else { return nil }
        self.ticks = ticks
        self.timescale = timescale
        self.step = 30 * Int64(timescale)
    }

    var startIndex: Int { 0 }
    var endIndex: Int { Int((ticks - 1) / step) + 1 }

    subscript(index: Int) -> Part {
        precondition(indices.contains(index))
        let start = Int64(index) * step
        return Part(number: index + 1, start: start, duration: Swift.min(step, ticks - start),
                    timescale: timescale, totalTicks: ticks)
    }
}
