import Foundation

struct SourceFile: Sendable {
    let url: URL
    let isVideo: Bool
    var folder: URL { url.deletingLastPathComponent() }

    // A cleanup target must always come from a job that owns its own copy.
    private init(url: URL, isVideo: Bool) {
        self.url = url
        self.isVideo = isVideo
    }

    func cleanUp(keepingResult: Bool) {
        try? FileManager.default.removeItem(at: keepingResult ? url : folder)
    }

    static var root: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("TeshamHD", isDirectory: true)
    }

    // The provider owns its file. Keep a private copy only for this job.
    static func copy(_ source: URL, video: Bool) throws -> Self {
        let manager = FileManager.default
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let ext = source.pathExtension.isEmpty ? (video ? "mov" : "jpg") : source.pathExtension
        let local = folder.appendingPathComponent("input").appendingPathExtension(ext)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try manager.copyItem(at: source, to: local)
            return Self(url: local, isVideo: video)
        } catch {
            try? manager.removeItem(at: folder)
            throw error
        }
    }
}

enum MediaFailure: LocalizedError {
    case unavailable, invalid, encoding, photosDenied, saveFailed

    var errorDescription: String? {
        switch self {
        case .unavailable: return "Не удалось открыть файл. Если он в iCloud, сначала загрузите оригинал на iPhone."
        case .invalid: return "Не удалось прочитать файл. Выберите другое фото или видео."
        case .encoding: return "Не удалось подготовить файл. Проверьте свободное место и попробуйте снова."
        case .photosDenied: return "Разрешите Tesham HD добавлять файлы в «Фото» в настройках iPhone или выберите «Поделиться»."
        case .saveFailed: return "Не удалось сохранить результат. Проверьте свободное место."
        }
    }
}

struct ExportedItem: Sendable {
    let url: URL
    let duration: TimeInterval?
}

struct Output: Sendable {
    let folder: URL
    let items: [ExportedItem]
    var files: [URL] { items.map(\.url) }
    let isVideo: Bool
    let inputBytes: Int64
    let outputBytes: Int64

    init(source: SourceFile, items: [ExportedItem]) throws {
        guard !items.isEmpty else { throw MediaFailure.encoding }
        self.folder = source.folder
        self.items = items
        self.isVideo = source.isVideo
        self.inputBytes = try Self.bytes(source.url)
        self.outputBytes = try items.reduce(Int64.zero) { total, item in
            try total + Self.bytes(item.url)
        }
    }

    func discard() {
        try? FileManager.default.removeItem(at: folder)
    }

    static func bytes(_ url: URL) throws -> Int64 {
        let info = try url.resourceValues(forKeys: [.fileSizeKey])
        guard let n = info.fileSize, n > 0 else {
            throw MediaFailure.encoding
        }
        return Int64(n)
    }

    var summary: String {
        guard isVideo else { return "Фото · JPEG" }
        let count = items.count
        let word: String
        switch (count % 100, count % 10) {
        case (11...14, _): word = "частей"
        case (_, 1): word = "часть"
        case (_, 2...4): word = "части"
        default: word = "частей"
        }
        return "\(count) \(word) · MP4"
    }

    static func sizeText(_ bytes: Int64) -> String {
        bytes.formatted(.byteCount(style: .file).locale(Locale(identifier: "ru_RU")))
    }
}
