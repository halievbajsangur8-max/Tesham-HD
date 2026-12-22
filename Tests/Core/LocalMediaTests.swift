import XCTest
#if SWIFT_PACKAGE
@testable import TeshamCore
#else
@testable import TeshamHD
#endif

final class LocalMediaTests: XCTestCase {
    private let payload = Data((0...255).map(UInt8.init))

    private func localFile() throws -> URL {
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        try payload.write(to: original)
        return original
    }

    func testCancelRemovesOnlyOwnCopyAndPartialOutputs() throws {
        let original = try localFile()
        defer { try? FileManager.default.removeItem(at: original) }
        let first = try SourceFile.copy(original, video: true)
        let second = try SourceFile.copy(original, video: true)
        defer { second.cleanUp(keepingResult: false) }
        XCTAssertNotEqual(first.folder, second.folder)
        XCTAssertNotEqual(first.url, original)
        XCTAssertEqual(try Data(contentsOf: first.url), payload)
        try Data([1]).write(to: first.folder.appendingPathComponent("partial.mp4"))
        first.cleanUp(keepingResult: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.folder.path))
        XCTAssertEqual(try Data(contentsOf: second.url), payload)
        XCTAssertEqual(try Data(contentsOf: original), payload)
    }

    func testResultSizesAndDiscardKeepOriginal() throws {
        let original = try localFile()
        defer { try? FileManager.default.removeItem(at: original) }
        let source = try SourceFile.copy(original, video: true)
        defer { source.cleanUp(keepingResult: false) }
        let plan = try XCTUnwrap(ClipPlan(ticks: 65, timescale: 1))
        let items = try plan.map { part in
            let url = source.folder.appendingPathComponent(part.fileName)
            try Data(repeating: 1, count: part.number * 100).write(to: url)
            return ExportedItem(url: url, duration: Double(part.duration))
        }
        let result = try Output(source: source, items: items)
        XCTAssertEqual(result.inputBytes, Int64(payload.count))
        XCTAssertEqual(result.outputBytes, 600)
        XCTAssertEqual(result.summary, "3 части · MP4")
        source.cleanUp(keepingResult: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.url.path))
        XCTAssertEqual(try result.files.map(Output.bytes), [100, 200, 300])
        result.discard()
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.folder.path))
        XCTAssertEqual(try Data(contentsOf: original), payload)
    }

    func testEmptyOrMissingResultsCannotBeShared() throws {
        let original = try localFile()
        defer { try? FileManager.default.removeItem(at: original) }
        let source = try SourceFile.copy(original, video: true)
        defer { source.cleanUp(keepingResult: false) }
        let url = source.folder.appendingPathComponent("empty.mp4")
        let part = ExportedItem(url: url, duration: 1)
        XCTAssertThrowsError(try Output(source: source, items: []))
        XCTAssertThrowsError(try Output(source: source, items: [part]))
        try Data().write(to: url)
        XCTAssertThrowsError(try Output(source: source, items: [part]))
    }
}
