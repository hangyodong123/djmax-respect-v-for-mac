# DJMAX Mac Launcher (Open-Source Low-Latency Edition)

Apple Silicon(M1 ~ M4) 맥북에서 **《디제이맥스 리스펙트 V (DJMAX RESPECT V)》**를 저지연 사운드(CoreAudio ASIO), 120Hz ProMotion 직결(DXMT Metal), 하드웨어 BGA 디코딩(VideoToolbox)으로 쾌적하게 플레이하기 위한 오픈소스 전용 구동기입니다.

> **법적·계정 안전 원칙:** 정품 Steam 클라이언트를 통해 실행하며, `DJMAX RESPECT V.exe`나 안티치트 모듈을 수정하거나 우회하지 않습니다. 오직 macOS 호스트 설정과 오픈소스 호환 계층(`Wine`, `DXMT`, `MacCoreASIO`)만 최적화합니다.

---

## 주요 기능

1. **`MacCoreASIO` 네이티브 ASIO 2.3 드라이버 (`driver/maccoreasio/`)**
   - `F10 -> SOUND -> ASIO`에서 `DJMAX Mac CoreASIO`를 직접 선택할 수 있는 Wine builtin COM 드라이버(`maccoreasio.dll` + `maccoreasio.so`)입니다.
   - macOS CoreAudio 실시간 스레드에 32 / 64 / 128 Samples(48,000 Hz)로 직결해 실측 `3.58ms` 하드웨어 출력 지연을 달성하면서도, Discord·YouTube 소리를 음소거하지 않습니다.
2. **커스텀 CrossOver 26.3.0 오픈소스 Wine + DXMT Metal 엔진 (`scripts/patches/`)**
   - `01-winecoreaudio-lowlatency-period.patch`: 기본 Wine 오디오 버퍼 하한(5~10ms)을 `DJMAX_AUDIO_PERIOD_FRAMES`(0.67~2.67ms)로 축소
   - `02-kernelbase-steam-inproc-gpu.patch`: Steam 원본 파일 수정 없이 `steamwebhelper.exe`에 `--in-process-gpu`를 자동 적용해 DXMT 환경의 Steam 로그인 검은 화면 해결
   - `03-mfplat-dxmt-bga-video.patch`: Unity 6 `VideoPlayer`의 `MFCreateDXGIDeviceManager` 경로를 정리해 Apple VideoToolbox(`vtdec_hw`)로 풀컬러 BGA 영상 정상 재생
3. **자동 하드웨어 감지 & 3모드 원클릭 UI (`Sources/DJMAXLauncher/`)**
   - 맥북 칩셋, RAM, 디스플레이 주사율, macOS 저전력 모드를 실시간 감지해 `자동 최적 모드 (권장)`, `극한 판정 모드`, `저발열 · 배터리 모드`를 자동 세팅합니다.
   - 게임 중 영문(`ABC`) 입력기 잠금·키 길게 누르기 차단을 적용하고, 게임 종료 또는 비정상 종료 시 `WatchdogGuard`가 원래 한/영 입력기와 오디오 설정을 자동 복구합니다.
   - 내장 SSD 용량이 부족한 맥북을 위해 외장 SSD `steamapps` 폴더 연결을 지원합니다.

---

## 빠른 시작 (Quick Start)

### 1. 런처 앱 및 CLI 빌드
```bash
chmod +x scripts/package-app.sh scripts/install-engine.sh scripts/build-custom-engine.sh
./scripts/package-app.sh
```
완료되면 `dist/DJMAX Launcher.app`과 `.build/release/djmax-cli`가 생성됩니다.

### 2. 기본 런타임 및 DXMT 설치 (~250 MB)
```bash
./scripts/install-engine.sh
```

### 3. 커스텀 저지연 Wine 엔진 + MacCoreASIO 빌드 (권장, Wi-Fi 환경 약 5분)
```bash
./scripts/build-custom-engine.sh
```
이 스크립트가 CrossOver 26.3.0 오픈소스 Wine에 패치 3종, `winegstreamer`(Apple VideoToolbox BGA), `DXMT`, `MacCoreASIO` 드라이버까지 자동으로 빌드·설치합니다.

### 4. 환경 진단 및 실행
```bash
./.build/release/djmax-cli doctor
open "dist/DJMAX Launcher.app"
```
런처에서 **`원클릭 Steam 설치`**(최초 1회) → **`Steam 열기`**로 로그인 및 DJMAX 설치 → **`DJMAX RESPECT V 실행`**을 누르면 됩니다. 인게임 로비에서 `F10 -> SOUND` 메뉴의 출력 장치를 **`DJMAX Mac CoreASIO`**로 선택하세요.

---

## 라이선스
* 런처 UI, 호스트 최적화 엔진, CLI (`Sources/`, `Tests/`): **MIT License** ([LICENSE](LICENSE))
* Wine 패치 및 `MacCoreASIO` Wine Builtin 드라이버 (`scripts/patches/`, `driver/maccoreasio/`): **LGPL-2.1-or-later** ([LICENSE-LGPL-2.1](LICENSE-LGPL-2.1))
