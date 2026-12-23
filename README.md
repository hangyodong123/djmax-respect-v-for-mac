# DJMAX Mac Launcher (Open-Source Low-Latency Edition)

Apple Silicon(M1 ~ M4) 맥북에서 **《디제이맥스 리스펙트 V (DJMAX RESPECT V)》**를 저지연 사운드(CoreAudio ASIO), 120Hz ProMotion 직결(DXMT Metal), 하드웨어 BGA 디코딩(VideoToolbox)으로 쾌적하게 플레이하기 위한 오픈소스 전용 구동기입니다.

> **법적·계정 안전 원칙:** 정품 Steam 클라이언트를 통해 실행하며, `DJMAX RESPECT V.exe`나 안티치트 모듈을 수정하거나 우회하지 않습니다. 오직 macOS 호스트 설정과 오픈소스 호환 계층(`Wine`, `DXMT`, `MacCoreASIO`)만 최적화합니다.

---

## 주요 기능

1. **`MacCoreASIO` 네이티브 ASIO 2.3 드라이버 (`driver/maccoreasio/`)**
   - `F10 -> SOUND -> ASIO`에서 `DJMAX Mac CoreASIO`를 직접 선택할 수 있는 Wine builtin COM 드라이버(`maccoreasio.dll` + `maccoreasio.so`)입니다.
   - macOS CoreAudio 실시간 스레드에 32 / 64 / 128 Samples(48,000 Hz)로 직결해 드라이버·HAL 버퍼 구간 기준 `3.58ms`(64 Samples) 저지연을 달성하면서도, Discord·YouTube 소리를 음소거하지 않습니다. (참고: 맥북 내장 스피커는 Apple 자체 스피커 DSP 스트림 지연 `+14.38ms`가 추가되므로, 3.5mm 유선 이어폰/DAC 사용 시 가장 짧습니다.)
2. **커스텀 CrossOver 26.3.0 오픈소스 Wine + DXMT Metal 엔진 (`scripts/patches/`)**
   - `01-winecoreaudio-lowlatency-period.patch`: 기본 Wine 오디오 버퍼 하한(5~10ms)을 `DJMAX_AUDIO_PERIOD_FRAMES`(0.67~2.67ms)로 축소
   - `02-kernelbase-steam-inproc-gpu.patch`: Steam 원본 파일 수정 없이 `steamwebhelper.exe`에 `--in-process-gpu`를 자동 적용해 DXMT 환경의 Steam 로그인 검은 화면 해결
   - `03-mfplat-dxmt-bga-video.patch`: Unity 6 `VideoPlayer`의 `MFCreateDXGIDeviceManager` 경로를 정리해 Apple VideoToolbox(`vtdec_hw`)로 풀컬러 BGA 영상 정상 재생
   - `04-winemac-raw-key-fastpath.patch`: `DJMAX_RAW_KEY_FASTPATH=1`일 때 일반 키(`KeyDown`/`KeyUp`) 및 좌·우 Shift 사이드 트랙(`FlagsChanged`)을 `NSApplication` 메뉴 탐색 없이 `WineWindow`로 직결하고, 매 키 입력마다 발생하던 메인 스레드 IME 조회(`ImmProcessKey`) 대기 시간을 약 34% 단축하며, 게임 프로세스 내부에서 `NSActivityLatencyCritical`을 활성화해 macOS App Nap·타이머 병합을 해제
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
이 스크립트가 CrossOver 26.3.0 오픈소스 Wine에 패치 4종, `winegstreamer`(Apple VideoToolbox BGA), `DXMT`, `MacCoreASIO` 드라이버까지 자동으로 빌드·설치합니다.

### 4. 환경 진단 및 실행
```bash
./.build/release/djmax-cli doctor
open "dist/DJMAX Launcher.app"
```
런처에서 **`원클릭 Steam 설치`**(최초 1회) → **`Steam 열기`**로 로그인 및 DJMAX 설치 → **`DJMAX RESPECT V 실행`**을 누르면 됩니다.

---

## 검증된 인게임 권장 세팅 (F10)

맥북 ProMotion(120Hz) 실측 기준으로 검증된 권장 조합입니다. (런처 상단 **`인게임 권장 세팅`** 버튼에서도 언제든 확인할 수 있습니다.)

| 메뉴 | 권장 설정 | 비고 |
|---|---|---|
| **런처 모드** | `자동 최적 모드 (권장)` | `64 Samples (3.58ms)` · `MacCoreASIO` · 수동 주사율 `제한 없음` |
| **DISPLAY** | `Windowed` · `1800 x 1013` · `120 fps` 또는 `240 fps` | 런처 수동 주사율 `제한 없음` (`120 fps` 저발열·기본 / `240 fps` 최소 지연·부드러운 낙하) |
| **SOUND** | `[ASIO] DJMAX Mac CoreASIO` | 내장 스피커 또는 유선 이어폰 권장 (블루투스 비권장) |
| **CONTROL** | `입력 확인 빈도 1000 (1ms)` | 내장 키보드·1000Hz 유선 기계식 키보드 공통 권장 (`4000`은 CPU 과열 유발) |
| **BGA 영상** | `ON` 유지 가능 | VideoToolbox 하드웨어 디코딩으로 GPU 시간 `0.76~1.06ms` 수준 |

---

## 실측 검증 결과 (MacBook Pro M4 Pro · 48GB)

* **오디오 지연 (`MacCoreASIO` + 실제 `fmodstudio.dll`):** 드라이버·HAL 버퍼 기준 `64 Samples = 3.58ms`, `32 Samples = 2.92ms` (맥북 내장 스피커 자체 Apple DSP 스트림 지연 `+14.38ms` 포함 총 보고 지연 `19.29ms`, 유선 이어폰/DAC 연결 시 DSP 지연 제거)
* **키 입력 경로 (`04-winemac-raw-key-fastpath.patch`):** `ImmProcessKey` 호출당 `95.29us -> 63.15us` (약 34% 단축), 9키 동시입력 및 좌·우 Shift 독립 인식 통과
* **렌더링 · 스케줄링 (`DXMT v0.81` + Steam 오버레이 차단 + P/E 코어 격리):** 창모드 `1800 x 1013` · `120 fps` (또는 `240 fps`: `245~260 FPS`, GPU `0.52~0.83ms`), `DJMAX RESPECT V.exe`·`wineserver`에 macOS Tier-0 P-코어 우선순위(`taskpolicy -B -t 0 -l 0`) 적용 및 `steamwebhelper.exe` E-코어 격리(`-b -t 5 -l 5`, 종료 시 자동 원복)
* **실제 플레이 검증:** 맥북 내장 키보드·스피커 · 창모드 `1800 x 1013` · `120 fps` · `MacCoreASIO 64 Samples` 환경 `4B SC` **`99.98% MAX COMBO`** (`MAX 100%` 1003 / `90%` 2 / `80%` 이하 0 / `BREAK` 0)

---

## 라이선스
* 런처 UI, 호스트 최적화 엔진, CLI (`Sources/`, `Tests/`): **MIT License** ([LICENSE](LICENSE))
* Wine 패치 및 `MacCoreASIO` Wine Builtin 드라이버 (`scripts/patches/`, `driver/maccoreasio/`): **LGPL-2.1-or-later** ([LICENSE-LGPL-2.1](LICENSE-LGPL-2.1))
