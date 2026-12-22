import Foundation
import CoreTransferable
import UniformTypeIdentifiers
import Photos
import ImageIO
@preconcurrency import AVFoundation

extension SourceFile: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            try SourceFile.copy(received.file, video: true)
        }
        FileRepresentation(importedContentType: .image) { received in
            try SourceFile.copy(received.file, video: false)
        }
    }

    // A Files URL may point outside the app sandbox. Copy it while the grant is valid.
    static func openDocument(_ url: URL) async throws -> SourceFile {
        try Task.checkCancellation()
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var error: NSError?
        var result: Result<SourceFile, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { file in
            result = Result {
                let info = try file.resourceValues(forKeys: [.contentTypeKey, .isRegularFileKey])
                guard info.isRegularFile == true,
                      let type = info.contentType ?? UTType(filenameExtension: file.pathExtension),
                      type.conforms(to: .movie) || type.conforms(to: .image) else {
                    throw MediaFailure.invalid
                }
                return try copy(file, video: type.conforms(to: .movie))
            }
        }
        if let result { return try result.get() }
        if let error { throw error }
        throw MediaFailure.unavailable
    }
}

extension ExportedItem {
    // Decode on demand. A long movie should not retain a full-size image for each part.
    func thumbnail(maxPixels: Int) async throws -> CGImage {
        try Task.checkCancellation()
        if let duration {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            let side = CGFloat(maxPixels)
            generator.maximumSize = CGSize(width: side, height: side)
            let time = CMTime(seconds: min(0.5, duration / 2), preferredTimescale: 600)
            let frame = try await generator.image(at: time)
            return frame.image
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let input = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(input, 0, options as CFDictionary) else {
            throw MediaFailure.invalid
        }
        return image
    }
}

extension Output {
    func saveToPhotos() async throws {
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else { throw MediaFailure.photosDenied }
        try await PHPhotoLibrary.shared().performChanges {
            for file in files {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: isVideo ? .video : .photo, fileURL: file, options: nil)
            }
        }
    }
}
