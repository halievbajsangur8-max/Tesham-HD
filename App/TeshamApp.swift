import SwiftUI
import PhotosUI
import QuickLook
import UIKit
import UniformTypeIdentifiers

@main
struct TeshamApp: App {
    init() {
        // Only our scratch folder, never the originals in the photo library.
        try? FileManager.default.removeItem(at: SourceFile.root)
    }

    var body: some Scene {
        WindowGroup { Home() }
    }
}

private extension Color {
    static let canvas = Color(red: 0.041, green: 0.052, blue: 0.065)
    static let panel = Color(red: 0.099, green: 0.112, blue: 0.131)
    static let leaf = Color(red: 0.19, green: 0.89, blue: 0.53)
    static let muted = Color(red: 0.66, green: 0.69, blue: 0.73)
}

private extension View {
    func card() -> some View {
        self.padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.panel, in: RoundedRectangle(cornerRadius: 23, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).stroke(.white.opacity(0.055)))
    }
}

private struct WideButton: ButtonStyle {
    var primary = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(primary ? Color.canvas : .white)
            .background(primary ? Color.leaf : .panel, in: RoundedRectangle(cornerRadius: 17))
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

private struct Home: View {
    @StateObject private var studio = Studio()
    @State private var picked: PhotosPickerItem?
    @State private var showHelp = false
    @State private var showFiles = false
    @State private var preview: URL?
    @State private var share: ShareBatch?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image("Emblem").resizable().frame(width: 35, height: 35).accessibilityHidden(true)
                HStack(spacing: 5) {
                    Text("Tesham")
                    Text("HD").foregroundStyle(Color.leaf)
                }.font(.system(.title2, design: .rounded, weight: .bold))
                    .accessibilityElement(children: .combine)
                Spacer()
                Button { showHelp = true } label: {
                    Image(systemName: "questionmark").font(.headline)
                        .foregroundStyle(.white).frame(width: 34, height: 34)
                        .background(Color.panel, in: Circle()).frame(width: 44, height: 44)
                }.accessibilityLabel("Подсказки")
            }.padding(.leading, 20).padding(.trailing, 10).padding(.vertical, 10)

            switch studio.screen {
            case .pick:
                picker
            case let .processing(stage):
                WorkView(stage: stage, cancel: studio.cancel)
            case let .result(result):
                ResultView(result: result, studio: studio, preview: $preview, share: $share)
            }
        }
        .background(Color.canvas.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .tint(Color.leaf)
        .onChange(of: picked) { _, value in
            guard let value else { return }
            picked = nil
            studio.prepare(value)
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.movie, .image]) { result in
            switch result {
            case let .success(url): studio.prepare(document: url)
            case .failure: studio.notice = MediaFailure.unavailable.localizedDescription
            }
        }
        .sheet(isPresented: $showHelp) { HelpView() }
        .sheet(item: $share) { batch in
            ShareView(urls: batch.urls).presentationDetents([.medium, .large])
        }
        .alert("Tesham HD", isPresented: Binding(
            get: { studio.notice != nil },
            set: { if !$0 { studio.notice = nil } }
        )) {
            Button("Понятно", role: .cancel) { studio.notice = nil }
        } message: { Text(studio.notice ?? "") }
    }

    private var picker: some View {
        ScrollView {
            VStack(spacing: 18) {
                PhotosPicker(selection: $picked, matching: .any(of: [.videos, .images]),
                             preferredItemEncoding: .current) {
                    VStack(spacing: 12) {
                        Image(systemName: "plus")
                            .font(.system(size: 34, weight: .medium))
                            .foregroundStyle(Color.canvas)
                            .frame(width: 76, height: 76)
                            .background(Color.leaf, in: Circle())
                            .padding(11)
                            .background(Color.leaf.opacity(0.10), in: Circle())
                            .padding(.bottom, 8).accessibilityHidden(true)
                        Text("Выбрать видео или фото").font(.title3.bold()).foregroundStyle(.white)
                        Text("Обработка начнётся сразу\nпосле выбора в «Фото»")
                            .foregroundStyle(Color.muted).font(.subheadline)
                    }
                    .multilineTextAlignment(.center)
                    .padding(.vertical, 44).padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 302)
                    .background(
                        LinearGradient(colors: [Color(red: 0.075, green: 0.165, blue: 0.134), Color.panel],
                                       startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 28, style: .continuous)
                    )
                    .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(Color.leaf.opacity(0.6),
                                      style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [7, 7])))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button { showFiles = true } label: {
                    Label("Открыть из «Файлов»", systemImage: "folder")
                        .font(.headline).frame(minHeight: 44)
                }
                VStack(alignment: .leading, spacing: 16) {
                    feature("camera.filters", "Чётче детали", "Мягко повысим резкость фото или каждого кадра видео.")
                    Divider()
                    feature("scissors", "По 30 секунд", "Длинное видео разделим по порядку. Последнюю часть сохраним целиком.")
                }.card()
                Label("Оригинал останется без изменений", systemImage: "lock")
                    .font(.footnote).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                    .padding(.top, 4)
            }.padding(.horizontal, 18).padding(.vertical, 14)
        }
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.headline).foregroundStyle(Color.leaf)
                .frame(width: 40, height: 40)
                .background(Color.leaf.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.accessibilityElement(children: .combine)
    }
}

private struct WorkView: View {
    let stage: JobStage
    let cancel: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text("Обработка").font(.title2.bold()).padding(.top, 6)
                ZStack {
                    Circle().stroke(Color.white.opacity(0.065), lineWidth: 11)
                    if let progress = stage.progress {
                        Circle().trim(from: 0, to: CGFloat(progress))
                            .stroke(Color.leaf, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text("\(Int((progress * 100).rounded(.down)))%")
                            .font(.system(size: 37, weight: .semibold, design: .rounded))
                            .monospacedDigit().contentTransition(.numericText())
                    } else {
                        ProgressView().tint(Color.leaf).controlSize(.large)
                    }
                }
                .frame(width: 158, height: 158).padding(10)
                .accessibilityElement(children: .combine)
                VStack(spacing: 8) {
                    Text(stage.detail).font(.title3.bold()).foregroundStyle(Color.leaf)
                    if case .video = stage {
                        Text("Повышаем резкость видео").font(.subheadline).foregroundStyle(Color.muted)
                    }
                }.padding(.bottom, 8)
            }.multilineTextAlignment(.center).frame(maxWidth: .infinity).card()
                .padding(.horizontal, 18).padding(.vertical, 14)
            Text("Оставьте Tesham HD открытым, пока идёт обработка на iPhone.")
                .font(.subheadline).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                .padding(.horizontal, 34)
        }
        .safeAreaInset(edge: .bottom) {
            Button("Отменить", action: cancel).buttonStyle(WideButton(primary: false))
                .padding(18).background(Color.canvas)
        }
    }
}

private struct ResultView: View {
    let result: Output
    @ObservedObject var studio: Studio
    @Binding var preview: URL?
    @Binding var share: ShareBatch?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark").font(.title2.bold())
                        .frame(width: 50, height: 50)
                        .background(Color.leaf.opacity(0.13), in: Circle()).foregroundStyle(Color.leaf)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Готово").font(.title2.bold())
                        Text(result.summary).font(.subheadline).foregroundStyle(Color.muted)
                    }
                    Spacer()
                }
                HStack(spacing: 4) {
                    size("До", bytes: result.inputBytes)
                    Image(systemName: "arrow.right").foregroundStyle(Color.muted)
                    size("После", bytes: result.outputBytes)
                }.card()
                gallery
                Text("В меню «Поделиться» выберите WhatsApp и получателя. WhatsApp может дополнительно сжать файл.")
                    .font(.footnote).foregroundStyle(Color.muted).padding(.horizontal, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.horizontal, 18).padding(.vertical, 12)
        }
        .quickLookPreview($preview, in: result.files)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Button { share = ShareBatch(urls: result.files) } label: {
                    Label("Поделиться", systemImage: "square.and.arrow.up")
                }.buttonStyle(WideButton())
                Button { studio.save(result) } label: {
                    if studio.saving {
                        ProgressView().tint(Color.leaf).accessibilityLabel("Сохраняем")
                    } else {
                        Label(studio.saved ? "Сохранено в Фото" : "Сохранить в Фото",
                              systemImage: studio.saved ? "checkmark" : "square.and.arrow.down")
                    }
                }.buttonStyle(WideButton(primary: false)).disabled(studio.saved)
                Button("Выбрать ещё", action: studio.startOver)
                    .font(.headline).frame(minHeight: 44)
            }.disabled(studio.saving).padding(.horizontal, 18).padding(.top, 10)
                .background(Color.canvas)
        }
    }

    private func size(_ title: String, bytes: Int64) -> some View {
        VStack(spacing: 5) {
            Text(title).font(.subheadline).foregroundStyle(Color.muted)
            Text(Output.sizeText(bytes)).font(.headline.monospacedDigit())
                .multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }

    @ViewBuilder private var gallery: some View {
        if result.items.count == 1, let item = result.items.first {
            Button { preview = item.url } label: {
                Thumbnail(item: item, compact: false).frame(height: 228)
            }.buttonStyle(.plain).accessibilityLabel(result.isVideo ? "Посмотреть видео" : "Посмотреть фото")
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(result.items.indices, id: \.self) { i in
                        let item = result.items[i]
                        VStack(spacing: 0) {
                            Button { preview = item.url } label: {
                                Thumbnail(item: item, compact: true).frame(height: 165)
                            }.buttonStyle(.plain).accessibilityLabel("Посмотреть часть \(i + 1)")
                            HStack {
                                Text("Часть \(i + 1)").font(.subheadline.weight(.semibold))
                                Spacer(minLength: 0)
                                Button { share = ShareBatch(urls: [item.url]) } label: {
                                    Image(systemName: "square.and.arrow.up").frame(width: 44, height: 46)
                                }.accessibilityLabel("Поделиться частью \(i + 1)")
                            }.padding(.leading, 14)
                        }.frame(width: 156)
                            .background(Color.panel, in: RoundedRectangle(cornerRadius: 19))
                    }
                }.scrollTargetLayout()
            }.scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned)
        }
    }
}

private struct Thumbnail: View {
    let item: ExportedItem
    let compact: Bool
    @State private var frame: CGImage?
    @State private var failed = false

    var body: some View {
        Color.panel.overlay {
            if let frame {
                let image = Image(decorative: frame, scale: 1).resizable()
                image.scaledToFill().blur(radius: 18).opacity(0.35)
                image.scaledToFit()
            } else if !failed {
                ProgressView().tint(Color.leaf)
            } else if item.duration == nil {
                Image(systemName: "photo").font(.largeTitle).foregroundStyle(Color.leaf)
            }
        }
        .overlay {
            if let seconds = item.duration {
                Image(systemName: "play.fill").font(.headline).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(.black.opacity(0.55), in: Circle())
                Text(String(format: "0:%02d", max(1, Int(seconds.rounded(.up)))))
                    .font(.caption.bold().monospacedDigit()).foregroundStyle(.white)
                    .padding(.vertical, 4).padding(.horizontal, 8).background(.black.opacity(0.7), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(10)
            } else {
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.subheadline)
                    .foregroundStyle(.white).padding(9).background(.black.opacity(0.55), in: Circle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(10)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contentShape(Rectangle())
        .onDisappear { frame = nil }
        .task(id: item.url) {
            guard frame == nil else { return }
            failed = false
            do {
                let rendered = try await item.thumbnail(maxPixels: compact ? 500 : 1000)
                if !Task.isCancelled { frame = rendered }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

private struct ShareBatch: Identifiable {
    let id = UUID()
    let urls: [URL]
}

private struct ShareView: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct HelpView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    tip("lock", "Без интернета",
                        "Выберите локальный файл в «Фото» или «Файлах». Оригинал из iCloud нужно скачать заранее.")
                    tip("scissors", "По 30 секунд",
                        "Из 65 секунд получатся три части длиной 30, 30 и 5 секунд. Нажмите на миниатюру для просмотра.")
                    tip("square.and.arrow.up", "Отправка",
                        "В меню «Поделиться» сами выберите WhatsApp и получателя. Мессенджер может сжать файл.")
                    tip("square.and.arrow.down", "Сохранение",
                        "Сохраните результат до нового выбора или перезапуска. Оригинал останется на месте.")
                }.padding(18)
            }.background(Color.canvas.ignoresSafeArea())
                .navigationTitle("Подсказки")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        }.tint(Color.leaf).preferredColorScheme(.dark)
    }

    private func tip(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 13) {
            Image(systemName: icon).foregroundStyle(Color.leaf).frame(width: 34, height: 34)
                .background(Color.leaf.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(Color.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.card()
    }
}

#Preview("Выбор") { Home() }
#Preview("Подсказки") { HelpView() }

#Preview("Обработка") {
    WorkView(stage: .video(part: 2, total: 3, fraction: 0.68), cancel: {})
        .background(Color.canvas).preferredColorScheme(.dark)
}
