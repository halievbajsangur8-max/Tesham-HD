import XCTest
import AVFoundation
import CoreImage
import UIKit
import ImageIO
import UniformTypeIdentifiers
@testable import TeshamHD

final class TeshamHDTests: XCTestCase {
    func testThirtySecondParts() throws {
        for (seconds, expected) in [(1, [1]), (30, [30]), (31, [30, 1]),
                                    (60, [30, 30]), (65, [30, 30, 5])] {
            let time = CMTime(value: Int64(seconds * 600), timescale: 600)
            let parts = try ClipPlan(duration: time).map { $0.timeRange(from: .zero) }
            XCTAssertEqual(parts.map { $0.duration.seconds }, expected.map { Double($0) })
            var cursor = CMTime.zero
            for part in parts {
                XCTAssertEqual(cursor, part.start)
                cursor = CMTimeRangeGetEnd(part)
            }
            XCTAssertEqual(cursor, time)
        }
    }

    func testSubsecondRemainderAndInvalidInput() throws {
        let duration = CMTime(value: 36_001, timescale: 600)
        let segments = try ClipPlan(duration: duration).map { $0.timeRange(from: .zero) }
        XCTAssertEqual(segments.count, 3)
        XCTAssertEqual(try XCTUnwrap(segments.last).duration, CMTime(value: 1, timescale: 600))
        XCTAssertThrowsError(try ClipPlan(duration: .zero))
        XCTAssertThrowsError(try ClipPlan(duration: .indefinite))
    }

    func testNonZeroTrackStart() throws {
        let origin = CMTime(value: 3, timescale: 25)
        let plan = try ClipPlan(duration: CMTime(value: 60, timescale: 1))
        let ranges = plan.map { $0.timeRange(from: origin) }
        XCTAssertEqual(ranges[0].start, origin)
        XCTAssertEqual(CMTimeRangeGetEnd(ranges[0]), ranges[1].start)
        XCTAssertEqual(CMTimeRangeGetEnd(ranges[1]), CMTime(value: 1503, timescale: 25))
    }

    private func makePattern() -> CIImage {
        let area = CGRect(x: 0, y: 0, width: 96, height: 64)
        let field = CIImage(color: CIColor(red: 0.35, green: 0.35, blue: 0.35)).cropped(to: area)
        let bar = CIImage(color: CIColor(red: 0.65, green: 0.65, blue: 0.65))
            .cropped(to: CGRect(x: 48, y: 0, width: 48, height: 64))
        return bar.composited(over: field).clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 1.5])
            .cropped(to: area)
    }

    func testLuminanceSharpeningChangesRealPixels() throws {
        let source = makePattern()
        let result = try Processor.sharpen(source)
        XCTAssertEqual(source.extent, result.extent)
        let context = CIContext()
        let color = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        func sample(_ image: CIImage, x: Int) -> Int {
            var pixel = [UInt8](repeating: 0, count: 4)
            pixel.withUnsafeMutableBytes { bytes in
                context.render(image, toBitmap: bytes.baseAddress!, rowBytes: 4,
                               bounds: CGRect(x: CGFloat(x), y: 32, width: 1, height: 1),
                               format: .RGBA8, colorSpace: color)
            }
            return Int(pixel[0])
        }
        let before = sample(source, x: 48) - sample(source, x: 47)
        let after = sample(result, x: 48) - sample(result, x: 47)
        XCTAssertGreaterThan(after, before)
        XCTAssertEqual(sample(source, x: 10), sample(result, x: 10), accuracy: 1)
    }

    func testPhotoExport() async throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: input) }
        let color = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        try CIContext().writeJPEGRepresentation(of: makePattern(), to: input, colorSpace: color, options: [:])
        let source = try SourceFile.copy(input, video: false)
        defer { try? FileManager.default.removeItem(at: source.folder) }
        let result = try await Processor.run(source) { _ in }
        XCTAssertEqual(result.files.count, 1)
        let url = try XCTUnwrap(result.files.first)
        XCTAssertEqual(url.pathExtension, "jpg")
        let image = try XCTUnwrap(CIImage(contentsOf: url))
        XCTAssertEqual(image.extent.size, CGSize(width: 96, height: 64))
        XCTAssertTrue(FileManager.default.fileExists(atPath: input.path))
    }

    func testPhotoOrientationPreviewAndOriginalBytes() async throws {
        let input = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: input) }
        let pattern = makePattern()
        let frame = try XCTUnwrap(CIContext().createCGImage(pattern, from: pattern.extent))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            input as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, frame, [kCGImagePropertyOrientation: 6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let original = try Data(contentsOf: input)
        let source = try await SourceFile.openDocument(input)
        defer { try? FileManager.default.removeItem(at: source.folder) }
        let output = try await Processor.run(source) { _ in }
        let item = try XCTUnwrap(output.items.first)
        let jpeg = try Data(contentsOf: item.url)
        XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8])
        XCTAssertEqual(output.inputBytes, Int64(original.count))
        XCTAssertEqual(output.outputBytes, Int64(jpeg.count))
        let result = try XCTUnwrap(CIImage(contentsOf: item.url, options: [.applyOrientationProperty: true]))
        XCTAssertEqual(result.extent.size, CGSize(width: 64, height: 96))
        let thumb = try await item.thumbnail(maxPixels: 48)
        XCTAssertEqual(thumb.width, 32)
        XCTAssertEqual(thumb.height, 48)
        XCTAssertEqual(try Data(contentsOf: input), original)
    }

    func testSilent30Seconds() async throws {
        try await checkMovie("Silent30", durations: [30], size: CGSize(width: 320, height: 180), sound: false)
    }

    func testRotated60SecondsInOrder() async throws {
        try await checkMovie("Rotated60", durations: [30, 30], size: CGSize(width: 180, height: 320), sound: true)
    }

    func testVideoExportWithSound65Seconds() async throws {
        try await checkMovie("Fixture", durations: [30, 30, 5], size: CGSize(width: 160, height: 288), sound: true)
    }

    func testDownsampleUHD() async throws {
        try await checkMovie("UHD", durations: [0.5], size: CGSize(width: 1920, height: 1080), sound: false)
    }

    private func fixtureURL(_ name: String) throws -> URL {
        try XCTUnwrap(Bundle(for: TeshamHDTests.self).url(forResource: name, withExtension: "mp4"))
    }

    @MainActor
    private func checkMovie(_ name: String, durations: [Double], size: CGSize, sound: Bool) async throws {
        let fixture = try fixtureURL(name)
        let original = try Data(contentsOf: fixture)
        let source = try await SourceFile.openDocument(fixture)
        defer { try? FileManager.default.removeItem(at: source.folder) }
        var events: [JobStage] = []
        let output = try await Processor.run(source) { events.append($0) }
        XCTAssertEqual(output.files.map(\.lastPathComponent),
                       durations.indices.map { String(format: "Tesham-HD-%03d.mp4", $0 + 1) })
        XCTAssertEqual(output.items.compactMap(\.duration), durations)
        XCTAssertEqual(output.inputBytes, Int64(original.count))
        XCTAssertEqual(output.outputBytes, try output.files.map { try Output.bytes($0) }.reduce(0, +))
        XCTAssertEqual(try Data(contentsOf: fixture), original)
        XCTAssertEqual(events.last, .finishing)
        let progress = events.compactMap(\.progress)
        XCTAssertEqual(progress.first, 0)
        XCTAssertEqual(progress.last, 1)
        XCTAssertEqual(progress, progress.sorted())
        for (index, item) in output.items.enumerated() {
            guard index < durations.count else { return XCTFail("Extra clip") }
            XCTAssertTrue(events.contains {
                if case let .video(part, total, _) = $0 {
                    return part == index + 1 && total == durations.count
                }
                return false
            })
            let asset = AVURLAsset(url: item.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let video = try await asset.loadTracks(withMediaType: .video)
            let audio = try await asset.loadTracks(withMediaType: .audio)
            let duration = try await asset.load(.duration)
            XCTAssertEqual(duration.seconds, durations[index], accuracy: 0.10)
            XCTAssertEqual(!audio.isEmpty, sound)
            if let audioTrack = audio.first {
                let audioRange = try await audioTrack.load(.timeRange)
                XCTAssertEqual(audioRange.duration.seconds, durations[index], accuracy: 0.10)
                try assertAudible(asset, track: audioTrack)
            }
            let track = try XCTUnwrap(video.first)
            let naturalSize = try await track.load(.naturalSize)
            let transform = try await track.load(.preferredTransform)
            let frame = CGRect(origin: .zero, size: naturalSize).applying(transform)
            XCTAssertEqual(frame.width, size.width, accuracy: 1)
            XCTAssertEqual(frame.height, size.height, accuracy: 1)
            let reader = try AVAssetReader(asset: asset)
            let samples = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            reader.add(samples)
            XCTAssertTrue(reader.startReading())
            var frameCount = 0
            while let buffer = samples.copyNextSampleBuffer() {
                frameCount += CMSampleBufferGetNumSamples(buffer)
            }
            XCTAssertEqual(reader.status, .completed)
            XCTAssertEqual(frameCount, Int(12 * durations[index]))
            let thumb = try await item.thumbnail(maxPixels: 144)
            XCTAssertLessThanOrEqual(max(thumb.width, thumb.height), 144)
            XCTAssertEqual(thumb.height > thumb.width, size.height > size.width)
            if name == "Rotated60" {
                // After a 90° CCW turn the left white stripe belongs at the bottom.
                // Keep the color sample away from the changing frame number in the middle.
                let stripe = try pixel(thumb, heightFraction: 0.06)
                XCTAssertTrue(stripe.prefix(3).allSatisfy { $0 > 210 })
                let color = try pixel(thumb, heightFraction: 0.25)
                if index == 0 { XCTAssertGreaterThan(color[0], color[2]) }
                else { XCTAssertGreaterThan(color[2], color[0]) }
            }
        }
    }

    private func pixel(_ frame: CGImage, heightFraction: CGFloat) throws -> [UInt8] {
        let source = CIImage(cgImage: frame)
        var pixel = [UInt8](repeating: 0, count: 4)
        let color = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        pixel.withUnsafeMutableBytes { bytes in
            CIContext().render(source, toBitmap: bytes.baseAddress!, rowBytes: 4,
                               bounds: CGRect(x: floor(source.extent.width * 0.25),
                                              y: floor(source.extent.height * heightFraction),
                                              width: 1, height: 1),
                               format: .RGBA8, colorSpace: color)
        }
        return pixel
    }

    private func assertAudible(_ asset: AVAsset, track: AVAssetTrack) throws {
        let reader = try AVAssetReader(asset: asset)
        let pcm = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(pcm)
        XCTAssertTrue(reader.startReading())
        defer { reader.cancelReading() }
        while let buffer = pcm.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            guard length > 0 else { continue }
            var bytes = [UInt8](repeating: 0, count: length)
            let status = bytes.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length, destination: $0.baseAddress!)
            }
            XCTAssertEqual(status, noErr)
            if bytes.contains(where: { $0 != 0 }) { return }
        }
        XCTFail("The exported track contains no audible samples")
    }

    func testCancellationBeforeExport() async throws {
        let source = try SourceFile.copy(fixtureURL("Fixture"), video: true)
        defer { try? FileManager.default.removeItem(at: source.folder) }
        let job = Task {
            try await Processor.run(source) { stage in
                if case .video = stage {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
        }
        do {
            _ = try await job.value
            XCTFail("A cancelled job must not return results")
        } catch is CancellationError {
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: source.folder.path),
                           [source.url.lastPathComponent])
        }
    }
}
