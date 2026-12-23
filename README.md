# DJMAX Mac Launcher

![DJMAX Mac Launcher 메인 화면](docs/img/launcher-main.png)

**DJMAX Mac Launcher**는 Apple Silicon(M1 ~ M4) 맥북에서 로키 스튜디오(Rocky Studio) 개발 · 네오위즈(NEOWIZ) 배급의 리듬게임 [DJMAX RESPECT V](https://store.steampowered.com/app/960170/DJMAX_RESPECT_V/)를 **저지연 오디오(CoreAudio ASIO), 120Hz ProMotion 직결(DXMT Metal), 하드웨어 BGA 디코딩(VideoToolbox)** 환경으로 쾌적하게 플레이할 수 있게 해 주는 오픈소스 전용 구동기입니다.

> [!IMPORTANT]
> **정품 · 계정 안전 원칙**
> 정품 Steam 클라이언트를 통해서만 실행하며, `DJMAX RESPECT V.exe`나 안티치트 모듈을 수정·변조·우회하지 않습니다. 오직 macOS 호스트 설정과 오픈소스 호환 계층(`Wine`, `DXMT`, `MacCoreASIO`)만 최적화합니다.

---

## 실제 구동 및 플레이 검증

![인게임 플레이 결과 - Tok! Tok! Tok! 4B SC 99.98% MAX COMBO](docs/img/ingame-result-9998.jpg)

- **검증 곡**: **Tok! Tok! Tok! — Lena** (`4B SC`)
- **결과**: **`99.98% MAX COMBO`** (`999,800점` · `MAX 100% 1003` / `MAX 90% 2` / `80% 이하 0` / `BREAK 0`)
- **측정 환경**: MacBook Pro (Apple M4 Pro · 48GB) · 맥북 내장 키보드 · 내장 스피커 · 창모드 `1800 × 1013` · `120 fps` · `MacCoreASIO 64 Samples`

---

## 지원 환경

- **하드웨어**: Apple Silicon 맥북 / 맥 (`M1`, `M2`, `M3`, `M4` 시리즈)
- **운영체제**: `macOS 14.0 (Sonoma)` 이상 (Command Line Tools 및 [Homebrew](https://brew.sh/) 필요)
- **게임**: Steam 정품 `DJMAX RESPECT V` 보유 (내장 SSD 용량이 부족하면 **외장 SSD**에 게임 폴더만 따로 연결할 수 있습니다)

---

## 설치 및 빠른 시작

### 1. 저장소 내려받기 및 런처 빌드
```bash
git clone https://github.com/hangyodong123/djmax-respect-v-mac.git
cd djmax-respect-v-mac
chmod +x scripts/package-app.sh scripts/install-engine.sh scripts/build-custom-engine.sh
./scripts/package-app.sh
```
빌드가 끝나면 `dist/DJMAX Launcher.app`이 생성됩니다. Spotlight나 응용 프로그램 폴더에서 편하게 실행하려면 `/Applications`로 복사해 두세요.

```bash
cp -R "dist/DJMAX Launcher.app" "/Applications/DJMAX Launcher.app"
```
> [!TIP]
> `/Applications/DJMAX Launcher.app`이 이미 설치되어 있으면, 이후 `./scripts/package-app.sh`를 다시 실행할 때 `/Applications` 버전도 자동으로 최신 빌드로 갱신됩니다.

### 2. 기본 런타임 및 DXMT 설치 (~250 MB)
```bash
./scripts/install-engine.sh
```

### 3. 커스텀 저지연 Wine 엔진 + MacCoreASIO 빌드 (권장 · 약 5분)
```bash
./scripts/build-custom-engine.sh
```
CrossOver 26.3.0 오픈소스 Wine에 리듬게임 전용 패치 4종, Apple VideoToolbox 하드웨어 BGA 디코딩, DXMT Metal, 네이티브 `MacCoreASIO` 드라이버를 한 번에 빌드·설치합니다.

### 4. Steam 설치 및 실행
1. `/Applications/DJMAX Launcher.app`을 실행합니다.
2. 최초 1회 **`원클릭 Steam 설치`**를 눌러 전용 Wine 보틀과 Steam을 설치합니다.
   - 내장 SSD 여유 공간이 부족하면 먼저 **`저장 폴더 변경 (외장 SSD)...`** 버튼으로 외장 SSD를 지정하세요.
3. **`Steam 열기`**를 눌러 Steam 로그인 후 `DJMAX RESPECT V`를 설치합니다.
4. 설치가 끝나면 런처에서 **`DJMAX RESPECT V 실행`**을 눌러 바로 플레이합니다.

---

## 최적 세팅 가이드

실측 검증을 통해 판정 안정성과 노트 낙하 부드러움이 가장 좋았던 핵심 세팅입니다.

> [!NOTE]
> 아래 세팅은 런처 우측 상단의 **`인게임 권장 세팅`** 버튼에서도 언제든 바로 확인할 수 있습니다.

### 1. 런처 세팅
| 항목 | 권장값 | 설명 |
|---|---|---|
| **플레이 모드** | `자동 최적 모드 (권장)` | `MacCoreASIO 64 Samples` · `48,000 Hz` · 수동 주사율 `제한 없음` 자동 적용 |
| **다른 앱 창 숨기기** | `ON` (고급 설정) | 게임 실행 시 배경 창·팝업을 숨겨 macOS `Direct` 직결 출력을 유지 |
| **방해 금지 모드 자동화** | `ON` (선택 · 아래 단축어 설정 참고) | 게임 중 macOS 알림 배너로 인한 순간 끊김 차단 |
| **Metal Performance HUD** | `OFF` (계측 시에만 `ON`) | 평소엔 끄고, 프레임 분석이 필요할 때만 켜서 `djmax-cli hud-report`로 확인 |

### 2. 인게임 세팅 (`F10`)
| 메뉴 | 권장 설정 | 비고 |
|---|---|---|
| **DISPLAY · 디스플레이 모드** | `Windowed` (창모드) | macOS에서 전체화면보다 `Direct` 직결과 판정이 안정적 |
| **DISPLAY · 해상도** | `1800 × 1013` | 14인치 맥북 프로 기준 가로 1:1 권장 |
| **DISPLAY · 초당 프레임 제한** | `120 fps` 또는 `240 fps` | `120 fps`(저발열·기본) / `240 fps`(120Hz 패널 2배수, 최소 지연·부드러운 낙하) |
| **SOUND · 재생 장치** | `[ASIO] DJMAX Mac CoreASIO` | 3.5mm 유선 이어폰·USB DAC 최우선 권장, 내장 스피커 가능 (블루투스 비권장) |
| **CONTROL · 입력 확인 빈도** | `1000 (1ms)` 또는 `500` | 맥북 내장·1000Hz 유선 키보드 공통 권장 (`4000`은 체감 이득 대비 발열 증가) |
| **GAME · BGA 영상** | `ON` 유지 가능 | VideoToolbox 하드웨어 가속으로 GPU 부하 약 `1ms` 미만 유지 |

### 3. macOS 필수 체크 & 방해 금지 모드 자동화 (1분)
- **저전력 모드 OFF**: `시스템 설정 > 배터리`에서 저전력 모드가 켜지면 `ProMotion 120Hz`가 `60Hz`로 제한됩니다.
- **고정 키 · 느린 키 OFF**: `시스템 설정 > 손쉬운 사용 > 키보드`에서 꺼 두어야 사이드 트랙(Shift) 연타 시 방해가 없습니다.
- **방해 금지 모드 자동화 (Apple 단축어 연동)**:
  플레이 도중 알림 배너가 한 번만 떠도 macOS가 `Direct` 직결을 `Composited`로 바꾸며 순간 끊김(`+8.3ms`)이 생길 수 있습니다. macOS 기본 **`단축어`** 앱에서 1줄짜리 단축어 2개만 만들어 두면 게임 실행·종료에 맞춰 자동으로 켜지고 꺼집니다 (`wine` 창으로 전환되어도 풀리지 않습니다).
  1. 이름 `DJMAX 방해금지 켜기` → 액션: **집중 모드 설정** → 방해 금지 모드를 **끌 때까지 켬**
  2. 이름 `DJMAX 방해금지 끄기` → 액션: **집중 모드 설정** → 방해 금지 모드를 **끔**
  3. 런처 고급 설정에서 **`게임 중 방해 금지 모드 자동화 (Apple 단축어 연동)`** 토글을 켭니다.

---

## 어떤 최적화가 들어가 있나요?

- **네이티브 `MacCoreASIO` 드라이버**: Windows ASIO 2.3 인터페이스를 macOS CoreAudio 실시간 스레드에 직접 연결합니다. `64 Samples (48kHz)` 저지연으로 동작하면서도 Discord·YouTube 소리를 끊지 않으며, Wine 시계(`mach_continuous_time`) 통일, 초기 버퍼 사전 충전, 순간 끊김(Underrun) 자동 재동기화를 지원합니다.
- **DXMT Metal 직결 & 하드웨어 BGA**: `dxgi.forceSDR=True`와 `d3d11.preferredMaxFrameRate=0`을 항상 명시해 HDR 합성 지연과 프레임 상한 간섭을 막고, Apple VideoToolbox(`vtdec_hw`)로 BGA 영상을 저전력 디코딩합니다.
- **키보드 저지연 직결 & 입력기 보호**: 일반 키와 좌·우 Shift를 `NSApplication` 메뉴 탐색 없이 게임 창으로 직결하고, 플레이 중 영문(`ABC`) 입력기 재잠금과 `ApplePressAndHold` 차단을 적용합니다.
- **프로세스 우선순위 & 자동 원상복구 (`WatchdogGuard`)**: `DJMAX RESPECT V.exe`와 `wineserver`를 Apple Silicon P-코어 최우선(`Tier-0`)으로 올리고, 백그라운드 `steamwebhelper.exe`는 E-코어로 격리합니다. 게임이 정상·비정상 종료되면 오디오 버퍼·샘플레이트·한/영 입력기·방해 금지 모드를 원래대로 자동 복구합니다.

<details>
<summary>개발자 · 고급 사용자용 상세 정보 (Wine 패치 4종 & CLI 도구)</summary>

#### 커스텀 Wine 패치 (`scripts/patches/`)
- `01-winecoreaudio-lowlatency-period.patch`: 기본 Wine 오디오 버퍼 하한(`5~10ms`)을 `DJMAX_AUDIO_PERIOD_FRAMES`(`0.67~2.67ms`)로 축소
- `02-kernelbase-steam-inproc-gpu.patch`: Steam 원본 수정 없이 `steamwebhelper.exe`에 `--in-process-gpu`를 자동 적용해 DXMT 환경의 Steam 검은 화면 해결
- `03-mfplat-dxmt-bga-video.patch`: Unity 6 `VideoPlayer`의 `MFCreateDXGIDeviceManager` 경로를 정리해 VideoToolbox 풀컬러 BGA 재생 지원
- `04-winemac-raw-key-fastpath.patch`: `KeyDown`/`KeyUp`/`FlagsChanged` 직결, 메인 스레드 IME 조회(`ImmProcessKey`) 캐싱, 게임 프로세스 내부 `NSActivityLatencyCritical` 적용

#### CLI 진단 도구 (`djmax-cli`)
```bash
CLI="/Applications/DJMAX Launcher.app/Contents/Resources/djmax-cli"

"$CLI" doctor        # 엔진 · CoreAudio 지연 · SSD 여유 공간 · 손쉬운 사용 키 통합 진단
"$CLI" audio-probe   # 현재 오디오 출력 장치의 실제 버퍼·스트림 지연(ms) 조회
"$CLI" hud-report    # Metal HUD 활성화 플레이 후 프레임 간격(p50/p95/p99/p99.9/최대) 분석
"$CLI" recover       # 비정상 종료 후 macOS 오디오 · 입력기 설정 수동 원복
```

</details>

---

## 자주 묻는 질문 (FAQ)

- **Q. 왜 전체화면 대신 창모드(`Windowed`)와 수동 주사율 `제한 없음`을 권장하나요?**
  macOS에서 DXMT 주사율 제한을 걸거나 전체화면(또는 화면 위에 다른 팝업 창이 겹친 상태)을 쓰면 하드웨어 직결(`Direct`)이 풀리고 합성(`Composited`)으로 바뀌어 표시 지연이 늘어납니다. 런처는 `제한 없음`으로 두고, 인게임 `F10`에서 `Windowed` + `120 fps` 또는 `240 fps`를 선택하는 조합이 가장 안정적입니다.
- **Q. 오디오 버퍼는 `64 Samples` 대신 `32 Samples`로 낮추면 무조건 좋은가요?**
  `64 → 32 Samples` 차이는 `0.67ms`인 반면, 맥북 내장 스피커 자체의 Apple DSP 스트림 지연만 `14.38ms`입니다. CPU 여유를 남기려면 `64 Samples`를 유지하고, 지연을 크게 줄이고 싶다면 **3.5mm 유선 이어폰이나 외장 USB DAC**을 연결하는 편이 효과가 훨씬 큽니다. 오디오 장치나 버퍼를 바꾼 뒤에는 인게임 판정 타이밍을 한 번 다시 맞춰 주세요.
- **Q. 게임이 갑자기 꺼져서 한/영 입력기나 오디오 설정이 안 돌아왔어요.**
  런처를 한 번 다시 열거나 터미널에서 `djmax-cli recover`를 실행하면 `WatchdogGuard`가 원래 설정으로 자동 복구합니다.

---

## 완전 삭제 안내

프로그램과 생성된 Wine 보틀 · 엔진 · 설정을 모두 깨끗하게 지우려면 아래 두 경로를 삭제하세요.

1. 설치한 런처 앱: `/Applications/DJMAX Launcher.app` (및 빌드 폴더 내 `dist/DJMAX Launcher.app`)
2. 엔진 · 보틀 · 설정 폴더: `~/Library/Application Support/DJMAXMac`
   - 외장 SSD에 게임 라이브러리를 연결한 경우, 지정했던 외장 SSD 폴더는 별도로 정리하세요.

---

## 라이선스 및 저작권 안내

- 런처 UI, 호스트 최적화 엔진, CLI (`Sources/`, `Tests/`): **MIT License** ([LICENSE](LICENSE))
- Wine 패치 및 `MacCoreASIO` Wine Builtin 드라이버 (`scripts/patches/`, `driver/maccoreasio/`): **LGPL-2.1-or-later** ([LICENSE-LGPL-2.1](LICENSE-LGPL-2.1))
- 《DJMAX RESPECT V》 게임 본체 및 리소스에 대한 모든 저작권은 NEOWIZ 및 Rocky Studio에 있습니다.
