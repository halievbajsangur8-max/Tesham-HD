import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
@preconcurrency import AVFoundation

enum JobStage: Equatable, Sendable {
    case importing
    case photo
    case video(part: Int, total: Int, fraction: Double)
    case finishing

    var progress: Double? {
        guard case let .video(_, _, fraction) = self else { return nil }
        return max(0, min(1, fraction))
    }

    var detail: String {
        switch self {
        case .importing: return "Открываем файл"
        case .photo: return "Повышаем резкость фото"
        case let .video(part, total, _): return "Часть \(part) из \(total)"
        case .finishing: return "Проверяем результат"
        }
    }
}

extension ClipPlan {
    init(duration: CMTime) throws {
        guard duration.isNumeric, duration.epoch == 0,
              let plan = ClipPlan(ticks: duration.value, timescale: duration.timescale) else {
            throw MediaFailure.invalid
        }
        self = plan
    }
}

extension ClipPlan.Part {
    func timeRange(from origin: CMTime) -> CMTimeRange {
        let offset = CMTime(value: start, timescale: timescale)
        return CMTimeRange(start: CMTimeAdd(origin, offset),
                           duration: CMTime(value: duration, timescale: timescale))
    }
}

enum Processor {
    typealias Update = @MainActor @Sendable (JobStage) -> Void
    private static let context = CIContext(options: [.cacheIntermediates: false])

    // Each concurrent frame gets its own filter. Extend the edges only while filtering.
    static func sharpen(_ input: CIImage) throws -> CIImage {
        let bounds = input.extent
        let filter = CIFilter.sharpenLuminance()
        filter.inputImage = input.clampedToExtent()
        let ratio = Float(max(bounds.width, bounds.height)) / 1920
        filter.radius = max(0.9, min(2.4, 1.35 * ratio))
        filter.sharpness = 0.54
        guard let image = filter.outputImage else { throw MediaFailure.encoding }
        return image.cropped(to: bounds)
    }

    private static func makePhoto(_ source: SourceFile) throws -> ExportedItem {
        try Task.checkCancellation()
        // Orient the original pixels once. Avoid carrying an EXIF rotation or GPS into the JPEG.
        guard let base = CIImage(contentsOf: source.url, options: [.applyOrientationProperty: true]),
              !base.extent.isEmpty, !base.extent.isInfinite,
              let rgb = CGColorSpace(name: CGColorSpace.sRGB) else { throw MediaFailure.invalid }
        let background = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: base.extent)
        let result = try sharpen(base.composited(over: background)).settingProperties([:])
        let file = source.folder.appendingPathComponent("Tesham-HD.jpg")
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        try Task.checkCancellation()
        try context.writeJPEGRepresentation(of: result, to: file, colorSpace: rgb, options: [quality: 0.94])
        return ExportedItem(url: file, duration: nil)
    }

    private static func makeVideo(_ source: SourceFile, update: @escaping Update) async throws -> [ExportedItem] {
        let asset = AVURLAsset(url: source.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let tracks = try await asset.loadTracks(withMediaType: .video)
        var enabled: AVAssetTrack?
        for candidate in tracks {
            if try await candidate.load(.isEnabled) {
                enabled = candidate
                break
            }
        }
        guard let track = enabled else { throw MediaFailure.invalid }
        let duration = try await asset.load(.duration)
        let trackRange = try await track.load(.timeRange)
        // Do not turn encoder padding or an initial empty edit into an extra video clip.
        let visible = CMTimeRangeGetIntersection(trackRange, otherRange: CMTimeRange(start: .zero, duration: duration))
        let plan = try ClipPlan(duration: visible.duration)
        try Task.checkCancellation()

        // AVFoundation applies preferredTransform to sourceImage and sizes the canvas accordingly.
        let composition = try await AVMutableVideoComposition.videoComposition(
            with: asset, applyingCIFiltersWithHandler: { request in
                do {
                    let result = try sharpen(request.sourceImage)
                    request.finish(with: result, context: context)
                } catch {
                    request.finish(with: error)
                }
            }
        )
        // Preserve the actual presentation times of variable-rate footage.
        composition.sourceTrackIDForFrameTiming = track.trackID

        var files: [ExportedItem] = []
        for part in plan {
            try Task.checkCancellation()
            let url = source.folder.appendingPathComponent(part.fileName)
            // This H.264/AAC preset caps the output at 1080p and never enlarges a small movie.
            // Export the original asset with its audio, using the same time range for both tracks.
            guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1920x1080),
                  session.supportedFileTypes.contains(.mp4) else { throw MediaFailure.encoding }
            session.timeRange = part.timeRange(from: visible.start)
            session.videoComposition = composition
            session.shouldOptimizeForNetworkUse = true
            session.metadata = []
            let count = plan.count
            let report: @Sendable (Double) async -> Void = { local in
                await update(.video(part: part.number, total: count, fraction: part.overallProgress(local)))
            }
            await report(0)
            try Task.checkCancellation()
            try await export(session, file: url, report: report)
            try Task.checkCancellation()
            await report(1)
            files.append(ExportedItem(url: url, duration: Double(part.duration) / Double(part.timescale)))
        }
        return files
    }

    private static func export(_ session: AVAssetExportSession, file: URL,
                               report: @escaping @Sendable (Double) async -> Void) async throws {
        let monitor = Task {
            if #available(iOS 18.0, *) {
                for await state in session.states(updateInterval: 0.15) {
                    if Task.isCancelled { break }
                    if case let .exporting(progress) = state {
                        await report(progress.fractionCompleted)
                    }
                }
            } else {
                while !Task.isCancelled {
                    await report(Double(session.progress))
                    do { try await Task.sleep(nanoseconds: 150_000_000) } catch { break }
                }
            }
        }
        do {
            if #available(iOS 18.0, *) {
                try await session.export(to: file, as: .mp4)
            } else {
                session.outputURL = file
                session.outputFileType = .mp4
                try await withTaskCancellationHandler(operation: {
                    try Task.checkCancellation()
                    await session.export()
                    try Task.checkCancellation()
                    if let error = session.error { throw error }
                    guard session.status == .completed else { throw MediaFailure.encoding }
                }, onCancel: { session.cancelExport() })
            }
        } catch {
            monitor.cancel()
            await monitor.value
            throw error
        }
        // Drain the observer before the next part so a stale progress update cannot move the UI back.
        monitor.cancel()
        await monitor.value
    }

    static func run(_ source: SourceFile, update: @escaping Update) async throws -> Output {
        try Task.checkCancellation()
        let items: [ExportedItem]
        if source.isVideo {
            items = try await makeVideo(source, update: update)
        } else {
            await update(.photo)
            items = [try makePhoto(source)]
        }
        try Task.checkCancellation()
        await update(.finishing)
        let output = try Output(source: source, items: items)
        try Task.checkCancellation()
        return output
    }
}
