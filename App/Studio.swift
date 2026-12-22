import SwiftUI
import PhotosUI
import UIKit

@MainActor
final class Studio: ObservableObject {
    enum Screen {
        case pick
        case processing(JobStage)
        case result(Output)
    }

    @Published private(set) var screen: Screen = .pick
    @Published private(set) var saving = false
    @Published private(set) var saved = false
    @Published var notice: String?
    private var running: Task<Void, Never>?
    private var activeID: UUID?

    func prepare(_ item: PhotosPickerItem) {
        start {
            guard let source = try await item.loadTransferable(type: SourceFile.self) else {
                throw MediaFailure.unavailable
            }
            return source
        }
    }

    func prepare(document: URL) {
        start { try await SourceFile.openDocument(document) }
    }

    private func start(load: @escaping () async throws -> SourceFile) {
        guard case .pick = screen else { return }
        let id = UUID()
        activeID = id
        screen = .processing(.importing)
        UIApplication.shared.isIdleTimerDisabled = true
        running = Task {
            var input: SourceFile?
            var completed = false
            defer {
                if let original = input {
                    Task.detached(priority: .utility) { [completed] in
                        original.cleanUp(keepingResult: completed)
                    }
                }
                if activeID == id { finish() }
            }
            do {
                let source = try await load()
                input = source
                try Task.checkCancellation()
                let output = try await Processor.run(source) { [weak self] stage in
                    guard let self, self.activeID == id else { return }
                    self.screen = .processing(stage)
                }
                try Task.checkCancellation()
                guard activeID == id else { return }
                completed = true
                screen = .result(output)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                guard activeID == id else { return }
                screen = .pick
                guard !Task.isCancelled else { return }
                if let problem = error as? MediaFailure {
                    notice = problem.localizedDescription
                } else {
                    notice = input == nil ? MediaFailure.unavailable.localizedDescription :
                        MediaFailure.encoding.localizedDescription
                }
            }
        }
    }

    private func finish() {
        UIApplication.shared.isIdleTimerDisabled = false
        activeID = nil
        running = nil
    }

    func cancel() {
        guard case .processing = screen else { return }
        running?.cancel()
        finish()
        screen = .pick
    }

    func startOver() {
        guard case let .result(result) = screen, !saving else { return }
        screen = .pick
        saved = false
        Task.detached(priority: .utility) { result.discard() }
    }

    func save(_ output: Output) {
        guard !saved && !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await output.saveToPhotos()
                saved = true
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                notice = (error as? MediaFailure)?.localizedDescription ?? MediaFailure.saveFailed.localizedDescription
            }
        }
    }
}
