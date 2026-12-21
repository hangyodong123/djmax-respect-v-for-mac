# DJMAX Mac Launcher (Open-Source Low-Latency Edition)

Apple Silicon(M1 ~ M4) 맥북에서 **《디제이맥스 리스펙트 V (DJMAX RESPECT V)》** 를 Windows 게이밍 환경에 뒤지지 않는 **초저지연(사운드·키보드·화면)** 과 **저발열** 로 플레이하기 위해 설계된 오픈소스 전용 구동기입니다.

> **법적·계정 안전 원칙:** 본 프로젝트는 정품 Steam 클라이언트를 통해 게임을 구동하며, `DJMAX RESPECT V.exe` 실행 파일이나 안티치트(`XIGNCODE3`)를 단 1바이트도 변조·우회하지 않습니다. 오직 하위 macOS 호스트 설정과 오픈소스 호환 계층(`Wine`, `DXMT`, `MacCoreASIO`)만 리듬게임에 맞게 최적화합니다.

---

## 기존 범용 구동(CrossOver 등) 대비 핵심 차별점

1. **`MacCoreASIO` 직결 오디오 아키텍처 (`driver/maccoreasio/`)**
   - 리듬게임 커뮤니티 표준 ASIO 최적화(`F10 -> SOUND -> ASIO`)를 macOS에서 가상 케이블이나 `JACK` 없이 네이티브로 구현합니다.
   - Windows WASAPI/`mmdevapi` 스택을 우회하고 **32 ~ 64 Samples (48kHz 기준 0.67ms ~ 1.33ms)** 버퍼로 macOS `CoreAudio` 실시간 스레드에 직결합니다.
   - 사운드카드를 독점해 디스코드·유튜브 소리가 먹통이 되는 Windows `ASIO4ALL`과 달리, **macOS CoreAudio 하드웨어 믹싱을 통해 초저지연 판정과 디스코드/유튜브 사운드를 동시에 사용**할 수 있습니다.
2. **키보드 입력 지터(Jitter) 제거 & 안전 복구 워치독(Watchdog)**
   - 게임 실행 중 영문(`ABC`) 입력기 고정, `ApplePressAndHoldEnabled` 지연 차단, `WINEMSYNC=1` 커널 세마포어 동기화 및 `winemac.drv` IME 우회 Fast-Path 지원.
   - 게임이 강제 종료되더라도 `WatchdogGuard`가 사용자의 기존 한/영 입력기·샘플레이트·버퍼 크기를 100% 자동 원복합니다.
3. **저발열 · 저지연 그래픽 페이싱 (맥북 무리 방지)**
   - 무의미한 300+ FPS GPU 풀로드 대신 **ProMotion 120Hz 정밀 페이싱(`d3d11.preferredMaxFrameRate=120`) + 최소 프레임 대기 큐**로 발열은 줄이고 입력 반응성은 높입니다.
   - 맥북 XDR 디스플레이 HDR 톤매핑 지연 우회(`dxgi.forceSDR=True`), 테두리 없는 창모드 기본 고정(화이트스크린 방지), **Apple VideoToolbox 하드웨어 BGA 디코딩(`vtdec_hw`)**, Steam 백그라운드 크로미움 경량화(`-nofriendsui -nochatui -silent`) 기본 탑재.
4. **내장 · 외장 SSD 경로 자유 분리**
   - 내장 SSD 여유 공간이 부족한 맥북 유저도 외장 NVMe/Thunderbolt SSD 폴더를 지정해 약 80GB+의 게임 데이터를 분리 설치할 수 있습니다.

---

## 빠른 시작 (Quick Start)

### 1. 런처 앱 및 CLI 빌드
```bash
chmod +x scripts/package-app.sh
./scripts/package-app.sh
```
빌드가 완료되면 `dist/DJMAX Launcher.app` 네이티브 앱과 CLI 도구가 생성됩니다.

### 2. 구동 엔진 설치 (`Wine Staging` + `DXMT`, 약 250MB)
```bash
./scripts/install-engine.sh
```

### 3. 시스템 및 오디오 지연시간(ms) 실측 진단
```bash
swift run djmax-cli doctor
```

---

## 라이선스
* 런처 UI 및 호스트 최적화 엔진 (`Sources/`): **MIT License**
* 커스텀 Wine 패치 및 `MacCoreASIO` 드라이버 (`driver/`, `scripts/patches/`): **LGPL-2.1-or-later / MIT**
