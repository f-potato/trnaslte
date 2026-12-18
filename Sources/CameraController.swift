import AVFoundation
import CoreImage
import Vision

struct OCRItem: Identifiable {
    let id = UUID()
    let text: String
    /// 세로(portrait) 이미지 기준 정규화 좌표, 원점 = 왼쪽 위
    let rect: CGRect
    /// 아직 번역이 안 됐을 때 같은 자리의 이전 번역을 임시로 표시
    var fallback: String? = nil
}

/// 카메라 프레임을 받아 일정 간격으로 일본어 OCR을 수행한다. (전부 기기 내 처리)
final class CameraController: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()

    /// OCR 결과 콜백: (인식된 항목, 세로 이미지 크기, 해당 프레임, OCR 소요 ms)
    var onResult: (([OCRItem], CGSize, CIImage, Int) -> Void)?
    var onError: ((String) -> Void)?

    /// OCR 최소 간격(초). 인식이 끝나면 거의 바로 다음 프레임을 처리한다.
    var interval: TimeInterval = 0.1

    private let sessionQueue = DispatchQueue(label: "camera.session")
    private let videoQueue = DispatchQueue(label: "camera.video")
    private var configured = false
    private var lastProcessed = Date.distantPast

    private let request: VNRecognizeTextRequest = {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate          // 일본어는 accurate 모드만 지원
        r.recognitionLanguages = ["ja-JP"]
        r.usesLanguageCorrection = false        // 끄면 더 빠름
        r.minimumTextHeight = 0.012             // 너무 작은 글자는 건너뛰어 속도 향상
        return r
    }()

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self else { return }
            guard granted else {
                self.onError?("카메라 권한이 필요합니다. 설정 > 카메라번역에서 허용해 주세요.")
                return
            }
            self.sessionQueue.async {
                if !self.configured { self.configure() }
                if !self.session.isRunning { self.session.startRunning() }
            }
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    private func configure() {
        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            onError?("카메라를 열 수 없습니다.")
            return
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
        ]
        output.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()

        do {
            try device.lockForConfiguration()
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            device.unlockForConfiguration()
        } catch {}

        configured = true
    }

    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = Date()
        guard now.timeIntervalSince(lastProcessed) >= interval,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastProcessed = now

        // 세로 모드 후면 카메라: 센서 이미지를 오른쪽으로 회전해서 인식
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .right, options: [:])
        let t0 = CFAbsoluteTimeGetCurrent()
        do { try handler.perform([request]) } catch { return }
        let ocrMs = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)

        let items: [OCRItem] = (request.results ?? []).compactMap { obs in
            guard let candidate = obs.topCandidates(1).first,
                  candidate.confidence >= 0.3,
                  containsJapanese(candidate.string) else { return nil }
            let b = obs.boundingBox // 원점 왼쪽 아래 → 왼쪽 위로 변환
            return OCRItem(text: candidate.string.trimmingCharacters(in: .whitespaces),
                           rect: CGRect(x: b.minX, y: 1 - b.maxY, width: b.width, height: b.height))
        }

        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        let portraitSize = CGSize(width: h, height: w)
        let frame = CIImage(cvPixelBuffer: pixelBuffer).oriented(.right)
        onResult?(items, portraitSize, frame, ocrMs)
    }
}

/// 히라가나/가타카나/한자가 하나라도 있으면 true
func containsJapanese(_ s: String) -> Bool {
    s.unicodeScalars.contains { u in
        switch u.value {
        case 0x3040...0x30FF,   // 히라가나, 가타카나
             0x3400...0x4DBF,   // 한자 확장 A
             0x4E00...0x9FFF,   // 한자
             0xFF66...0xFF9F:   // 반각 가타카나
            return true
        default:
            return false
        }
    }
}
