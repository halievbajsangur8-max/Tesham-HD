import XCTest
#if SWIFT_PACKAGE
@testable import TeshamCore
#else
@testable import TeshamHD
#endif

final class ClipPlanTests: XCTestCase {
    func testBoundariesAndOrder() throws {
        for (seconds, expected) in [(1, [1]), (29, [29]), (30, [30]), (31, [30, 1]),
                                    (60, [30, 30]), (65, [30, 30, 5]), (90, [30, 30, 30])] {
            for scale: Int32 in [1, 600, 12_288, 30_000, 90_000, .max] {
                let total = Int64(seconds) * Int64(scale)
                let plan = try XCTUnwrap(ClipPlan(ticks: total, timescale: scale))
                XCTAssertEqual(plan.map(\.duration), expected.map { Int64($0) * Int64(scale) })
                XCTAssertEqual(plan.map(\.number), Array(1...expected.count))
                var cursor: Int64 = 0
                for part in plan {
                    XCTAssertEqual(part.start, cursor)
                    cursor += part.duration
                }
                XCTAssertEqual(cursor, total)
            }
        }
    }

    func testOneTickEitherSideOfCut() throws {
        for seconds in [30, 60, 90] {
            for offset in -1...1 {
                let total = Int64(seconds * 600 + offset)
                let plan = try XCTUnwrap(ClipPlan(ticks: total, timescale: 600))
                XCTAssertEqual(plan.count, seconds / 30 + (offset > 0 ? 1 : 0))
                let last = try XCTUnwrap(plan.last)
                XCTAssertEqual(last.duration, offset > 0 ? 1 : 18_000 + Int64(offset))
                XCTAssertEqual(last.start + last.duration, total)
            }
        }
    }

    func testInvalidTimesAndLargeClock() throws {
        XCTAssertNil(ClipPlan(ticks: -1, timescale: 600))
        XCTAssertNil(ClipPlan(ticks: 0, timescale: 1))
        XCTAssertNil(ClipPlan(ticks: 1, timescale: 0))
        XCTAssertNil(ClipPlan(ticks: 1, timescale: -1))
        let plan = try XCTUnwrap(ClipPlan(ticks: .max, timescale: .max))
        let last = try XCTUnwrap(plan.last)
        XCTAssertEqual(last.start + last.duration, Int64.max)
    }

    func testDurationWeightedProgressAndNames() throws {
        let plan = try XCTUnwrap(ClipPlan(ticks: 65 * 600, timescale: 600))
        XCTAssertEqual(plan.map(\.fileName), ["Tesham-HD-001.mp4", "Tesham-HD-002.mp4", "Tesham-HD-003.mp4"])
        XCTAssertEqual(plan[0].overallProgress(-1), 0)
        XCTAssertEqual(plan[0].overallProgress(1), plan[1].overallProgress(0))
        XCTAssertEqual(plan[1].overallProgress(0.5), 45.0 / 65.0, accuracy: 1e-10)
        XCTAssertEqual(plan[2].overallProgress(0), 60.0 / 65.0, accuracy: 1e-10)
        XCTAssertEqual(plan[2].overallProgress(.nan), plan[2].overallProgress(0))
        XCTAssertEqual(plan[2].overallProgress(1.1), 1)
    }
}
