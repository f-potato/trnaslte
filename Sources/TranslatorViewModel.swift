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
    @Published var perf: String = ""          // 속도 표시 (인식 ms / 번역 ms)

    private var lastOcrMs = 0
    private var lastTrMs = 0

    let camera = CameraController()

    private var pending = Set<String>()
    private var continuation: AsyncStream<[String]>.Continuation?
    private var lastFrame: CIImage?
    private let ciContext = CIContext()

    var isFrozen: Bool { frozenImage != nil }

    init() {
        camera.onResult = { [weak self] items, size, frame, ms in
            Task { @MainActor in self?.handle(items: items, size: size, frame: frame, ocrMs: ms) }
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
                let t0 = Date()
                let responses = try await session.translations(from: requests)
                lastTrMs = Int(Date().timeIntervalSince(t0) * 1000)
                updatePerf()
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

    private func updatePerf() {
        perf = "인식 \(lastOcrMs)ms · 번역 \(lastTrMs)ms"
    }

    private func handle(items rawItems: [OCRItem], size: CGSize, frame: CIImage, ocrMs: Int) {
        guard !isFrozen else { return }
        lastOcrMs = ocrMs
        updatePerf()

        // 새로 인식된 문장이 아직 번역 전이면, 같은 자리에 있던 이전 번역을 임시로 보여준다
        let previous = items
        let newItems = rawItems.map { item -> OCRItem in
            guard translations[item.text] == nil else { return item }
            var copy = item
            let best = previous
                .map { ($0, overlap($0.rect, item.rect)) }
                .filter { $0.1 > 0.3 }
                .max { $0.1 < $1.1 }
            if let prev = best?.0 {
                copy.fallback = translations[prev.text] ?? prev.fallback
            }
            return copy
        }

        items = newItems
        imageSize = size
        lastFrame = frame

        guard let continuation else { return }
        let need = Set(newItems.map(\.text)).filter { translations[$0] == nil && !pending.contains($0) }
        guard !need.isEmpty else { return }
        pending.formUnion(need)
        continuation.yield(Array(need))
    }

    /// 두 박스가 겹치는 정도 (IoU, 0~1)
    private func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        guard !i.isNull, i.width > 0, i.height > 0 else { return 0 }
        let inter = i.width * i.height
        return inter / (a.width * a.height + b.width * b.height - inter)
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
