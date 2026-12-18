# 카메라번역 (일본어 → 한국어)

카메라에 비친 일본어를 실시간으로 한국어로 덮어 보여주는 iOS 앱.
OCR(Apple Vision)과 번역(Apple Translation) 모두 **기기 내 처리 → 데이터/API 키 불필요**.

- 요구사항: iPhone, iOS 18 이상
- 출국 전 필수: 설정 > 앱 > 번역 > 다운로드한 언어에서 **일본어, 한국어** 다운로드 (와이파이)

## 사용법
- 카메라를 일본어에 비추면 그 위에 한국어가 표시됩니다.
- ⏸ 버튼: 화면 고정 (카메라를 꺼서 배터리 절약, 천천히 읽기)
- 목록 버튼: 인식된 원문/번역을 리스트로 보기 (메뉴판 등)

## 빌드 & 설치 (Mac 없이)
1. GitHub에 **Public** 저장소를 만들고 이 폴더를 push
2. GitHub 저장소 > Actions > "Build IPA" 실행 완료 후 `CamTranslate-ipa` 아티팩트 다운로드 → 압축 해제 → `CamTranslate.ipa`
3. Windows에 iTunes, iCloud(**Apple 홈페이지 버전**), Sideloadly 설치
4. 아이폰을 USB로 연결 → Sideloadly에 ipa 끌어놓기 → Apple ID 입력 → Start
5. 아이폰:
   - 설정 > 일반 > VPN 및 기기 관리 > 내 Apple ID → 신뢰
   - 설정 > 개인정보 보호 및 보안 > 개발자 모드 → 켜기 (재부팅)

⚠️ 무료 Apple ID로 설치한 앱은 **7일 후 만료**됩니다. 출국 직전에 설치하세요.

## 구조
- `Sources/CameraController.swift` — 카메라 + Vision 일본어 OCR (0.4초 간격)
- `Sources/TranslatorViewModel.swift` — Translation 세션, 번역 캐시, 화면 고정
- `Sources/ContentView.swift` — 미리보기, 번역 오버레이, 목록
- `project.yml` — XcodeGen 프로젝트 정의
- `.github/workflows/build.yml` — 서명 없는 ipa 빌드
