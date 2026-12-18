import SwiftUI
import CoreImage
import Translation

@MainActor
final class TranslatorViewModel: ObservableObject {
    @Published var items: [OCRItem] = []
    @Published var translations: [String: String] = [:]   // 원문 → 번역 캐시
    @Published var imageSize: CGSize = .zero
    @Published var frozenImage: UIImage?
    @Published var status: String = "준비 중…"
    @Published var config: TranslationSession.Configuration?

    let camera = CameraController()

    private var pending = Set<String>()
    private var continuation: AsyncStream<[String]>.Continuation?
    private var lastFrame: CIImage?
    private let ciContext = CIContext()

    var isFrozen: Bool { frozenImage != nil }

    init() {
        camera.onResult = { [weak self] items, size, frame in
            Task { @MainActor in self?.handle(items: items, size: size, frame: frame) }
        }
        camera.onError = { [weak self] message in
            Task { @MainActor in self?.status = message }
        }
    }

    func start() {
        camera.start()
        if config == nil {
            config = TranslationSession.Configuration(
                source: Locale.Language(identifier: "ja"),
                target: Locale.Language(identifier: "ko"))
        }
    }

    /// .translationTask 안에서 호출됨. 이 함수가 살아있는 동안 번역 세션을 사용한다.
    func run(session: TranslationSession) async {
        status = "언어팩 확인 중…"
        do {
            // 언어팩이 없으면 다운로드 안내창이 뜸 (와이파이에서 미리 받아두기!)
            try await session.prepareTranslation()
        } catch {
            status = "번역 준비 실패: 설정 > 앱 > 번역에서 일본어·한국어를 다운로드해 주세요."
            return
        }
        status = ""

        let (stream, cont) = AsyncStream.makeStream(of: [String].self)
        continuation = cont
        pending.removeAll()
        defer { continuation = nil }

        for await batch in stream {
            let requests = batch.map { TranslationSession.Request(sourceText: $0, clientIdentifier: $0) }
            do {
                let responses = try await session.translations(from: requests)
                for r in responses {
                    translations[r.clientIdentifier ?? r.sourceText] = r.targetText
                }
                if status.hasPrefix("번역 오류") { status = "" }
            } catch {
                status = "번역 오류: \(error.localizedDescription)"
            }
            batch.forEach { pending.remove($0) }
        }
    }

    private func handle(items newItems: [OCRItem], size: CGSize, frame: CIImage) {
        guard !isFrozen else { return }
        items = newItems
        imageSize = size
        lastFrame = frame

        guard let continuation else { return }
        let need = Set(newItems.map(\.text)).filter { translations[$0] == nil && !pending.contains($0) }
        guard !need.isEmpty else { return }
        pending.formUnion(need)
        continuation.yield(Array(need))
    }

    /// 화면 고정 ↔ 실시간 전환. 고정 중에는 카메라를 꺼서 배터리를 아낀다.
    func toggleFreeze() {
        if isFrozen {
            frozenImage = nil
            items = []
            camera.start()
        } else {
            guard let frame = lastFrame,
                  let cg = ciContext.createCGImage(frame, from: frame.extent) else { return }
            frozenImage = UIImage(cgImage: cg)
            camera.stop()
        }
    }
}
