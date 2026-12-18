import SwiftUI
import AVFoundation
import Translation

struct ContentView: View {
    @StateObject private var vm = TranslatorViewModel()
    @State private var showList = false

    var body: some View {
        ZStack {
            GeometryReader { geo in
                ZStack {
                    CameraPreview(session: vm.camera.session)

                    if let image = vm.frozenImage {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    }

                    OverlayView(items: vm.items,
                                translations: vm.translations,
                                imageSize: vm.imageSize,
                                viewSize: geo.size)
                        .allowsHitTesting(false)
                }
            }
            .ignoresSafeArea()

            VStack {
                if !vm.status.isEmpty {
                    Text(vm.status)
                        .font(.footnote)
                        .padding(8)
                        .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
                        .foregroundStyle(.white)
                        .padding(.top, 8)
                }
                Spacer()
                if !vm.perf.isEmpty {
                    Text(vm.perf)
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.black.opacity(0.5), in: Capsule())
                        .foregroundStyle(.white.opacity(0.85))
                }
                controls
            }
            .padding()
        }
        .onAppear { vm.start() }
        .translationTask(vm.config) { session in
            await vm.run(session: session)
        }
        .sheet(isPresented: $showList) {
            TranslationListView(items: vm.items, translations: vm.translations)
        }
    }

    private var controls: some View {
        HStack(spacing: 40) {
            Button {
                showList = true
            } label: {
                Image(systemName: "list.bullet.rectangle")
                    .font(.title2)
                    .frame(width: 56, height: 56)
                    .background(.black.opacity(0.6), in: Circle())
            }
            .disabled(vm.items.isEmpty)

            Button {
                vm.toggleFreeze()
            } label: {
                Image(systemName: vm.isFrozen ? "play.fill" : "pause.fill")
                    .font(.title)
                    .frame(width: 76, height: 76)
                    .background(.white.opacity(0.9), in: Circle())
                    .foregroundStyle(.black)
            }

            Color.clear.frame(width: 56, height: 56)
        }
        .foregroundStyle(.white)
    }
}

/// 인식된 글자 위치에 한국어 번역을 덮어 그린다.
struct OverlayView: View {
    let items: [OCRItem]
    let translations: [String: String]
    let imageSize: CGSize
    let viewSize: CGSize

    var body: some View {
        ZStack {
            ForEach(items) { item in
                if let text = translations[item.text] ?? item.fallback {
                    let r = mapRect(item.rect)
                    Text(text)
                        .font(.system(size: max(10, r.height * 0.75), weight: .semibold))
                        .minimumScaleFactor(0.25)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.black)
                        .frame(width: max(r.width, 20), height: max(r.height, 14))
                        .background(Color.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 3))
                        .position(x: r.midX, y: r.midY)
                }
            }
        }
        .frame(width: viewSize.width, height: viewSize.height)
    }

    /// 정규화 좌표 → 화면 좌표 (aspect-fill, 가운데 정렬 기준)
    private func mapRect(_ r: CGRect) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let scale = max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        let ox = (viewSize.width - w) / 2
        let oy = (viewSize.height - h) / 2
        return CGRect(x: ox + r.minX * w, y: oy + r.minY * h, width: r.width * w, height: r.height * h)
    }
}

/// 원문/번역 목록 (메뉴판 등 긴 글을 볼 때)
struct TranslationListView: View {
    let items: [OCRItem]
    let translations: [String: String]

    var body: some View {
        NavigationStack {
            List(items.sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(translations[item.text] ?? "번역 중…")
                        .font(.body.weight(.semibold))
                    Text(item.text)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("번역 목록")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// 카메라 미리보기
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.backgroundColor = .black
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
