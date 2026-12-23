# DJMAX Mac Launcher

![DJMAX Mac Launcher 메인 화면](docs/img/launcher-main.png)

Apple Silicon(M1~M4) 맥북에서 [DJMAX RESPECT V](https://store.steampowered.com/app/960170/DJMAX_RESPECT_V/)를 최대한 윈도우 환경에 가깝게 플레이하기 위해 만든 오픈소스 전용 구동기입니다.

> [!IMPORTANT]
> 정품 Steam 클라이언트를 통해서만 실행하며, `DJMAX RESPECT V.exe`나 안티치트 모듈은 일절 건드리지 않습니다. 오직 macOS 호스트 설정과 오픈소스 호환 계층(`Wine`, `DXMT`, `MacCoreASIO`)만 최적화합니다.

---

## 기존 맥북 구동 방식(CrossOver, 가상머신)과 무엇이 다른가요?

CrossOver, Sikarugir, Parallels 같은 범용 도구로도 디제이맥스를 켤 수는 있습니다. 하지만 리듬게임은 "켜지느냐"보다 **키음 지연, 노트 낙하의 부드러움, 동시치기 판정 일관성**이 훨씬 중요합니다. 이 런처는 디제이맥스 한 게임의 판정 환경에만 집중해 아래 3가지를 직접 손봤습니다.

| 리듬게이머 핵심 요소 | 범용 도구 (CrossOver, Parallels 등) | **DJMAX Mac Launcher** |
|---|---|---|
| **오디오 지연 (ASIO)** | Wine 기본 WASAPI(`5~10ms` 하한)나 가상 사운드 카드를 거쳐 키음이 늦고 시계가 밀리기 쉬움 | **자체 `MacCoreASIO` 드라이버**를 내장해 `F10 > SOUND > ASIO`에서 바로 선택 가능. macOS CoreAudio 실시간 스레드에 `64 Samples (48kHz)`로 직결되며, 시계 동기화와 끊김 자동 복구까지 들어가 곡 후반까지 싱크가 유지됨 (Discord, YouTube 소리도 안 끊김) |
| **주사율과 노트 낙하** | macOS 화면 합성(`Composited`), HDR 전환, 알림 배너, BGA 디코딩 부하로 노트가 미세하게 튐 | DXMT 주사율 상한 해제(`preferredMaxFrameRate=0`), HDR 합성 차단(`forceSDR=True`), 배경 창 숨기기, 방해 금지 자동화로 **`Direct` 직결 유지**. 120Hz 화면에서 창모드 `120fps` 또는 2배수 `240fps` 구동과 Apple VideoToolbox 하드웨어 BGA(`GPU < 1ms`) 지원 |
| **키 입력과 판정 일관성** | 한/영 입력기 꼬임, 키 길게 누르기 지연(롱노트 끊김), App Nap 타이머 병합, Steam 백그라운드 부하를 수동 대응해야 함 | **커스텀 `winemac.drv` 패스트패스**로 일반 키와 좌/우 Shift(사이드 트랙) 신호를 macOS 메뉴 탐색 없이 게임 창으로 직결. 게임 내부 App Nap 및 타이머 병합 해제, 영문(`ABC`) 포커스 재잠금, `DJMAX` P-코어 최우선 + `steamwebhelper` E-코어 격리까지 자동 적용 |
| **비용과 관리** | 유료 구독이나 복잡한 수동 보틀 세팅 필요 | **100% 무료 오픈소스**, 맥북 사양 자동 감지 원클릭 세팅, 외장 SSD 연결, 종료 시 오디오/입력기 자동 복구 |

---

## 실제 구동 및 플레이 검증

![인게임 플레이 결과 - Tok! Tok! Tok! 4B SC 99.98% MAX COMBO](docs/img/ingame-result-9998.jpg)

- **검증 곡**: **Tok! Tok! Tok! (Lena)**, `4B SC`
- **기록**: **`99.98% MAX COMBO`** (`999,800점` / `MAX 100% 1003`, `MAX 90% 2`, `80% 이하 0`, `BREAK 0`)
- **환경**: MacBook Pro (Apple M4 Pro, 48GB), 맥북 내장 키보드, 내장 스피커, 창모드 `1800 × 1013`, `120 fps`, `MacCoreASIO 64 Samples`

---

## 설치 및 빠른 시작

**지원 환경**: Apple Silicon 맥 (`M1 ~ M4`), `macOS 14.0+`, [Homebrew](https://brew.sh/), 정품 Steam `DJMAX RESPECT V`

```bash
# 1. 저장소 내려받기 및 런처 빌드
git clone https://github.com/hangyodong123/djmax-respect-v-mac.git
cd djmax-respect-v-mac
chmod +x scripts/package-app.sh scripts/install-engine.sh scripts/build-custom-engine.sh
./scripts/package-app.sh
cp -R "dist/DJMAX Launcher.app" "/Applications/DJMAX Launcher.app"

# 2. 기본 런타임 및 DXMT 설치 (~250 MB)
./scripts/install-engine.sh

# 3. 커스텀 저지연 엔진 및 MacCoreASIO 빌드 (약 5분)
./scripts/build-custom-engine.sh
```

설치가 끝나면 `/Applications/DJMAX Launcher.app`을 열고 **`원클릭 Steam 설치`**(최초 1회) → **`Steam 열기`**로 로그인 및 게임 설치 → **`DJMAX RESPECT V 실행`**을 누르면 됩니다.

> [!TIP]
> 내장 SSD 용량이 부족하면 런처의 **`저장 폴더 변경 (외장 SSD)...`** 버튼으로 게임 폴더만 외장 SSD에 연결해 쓸 수 있습니다.

---

## 핵심 권장 세팅

실제 플레이와 로그 계측에서 판정과 노트 낙하가 가장 안정적이었던 조합입니다. 런처 우측 상단의 **`인게임 권장 세팅`** 버튼에서도 언제든 바로 확인할 수 있습니다.

| 구분 | 권장 설정 | 비고 |
|---|---|---|
| **런처 모드** | `자동 최적 모드 (권장)` | `MacCoreASIO 64 Samples`, `48kHz`, 수동 주사율 `제한 없음`, `다른 앱 창 숨기기 ON` |
| **DISPLAY (`F10`)** | `Windowed`, `1800 × 1013`, `120 fps` 또는 `240 fps` | 창모드 권장 (`120 fps` 저발열 기본 / `240 fps` 최소 지연 및 부드러운 낙하) |
| **SOUND (`F10`)** | `[ASIO] DJMAX Mac CoreASIO` | 3.5mm 유선 이어폰이나 USB DAC 우선 권장, 내장 스피커 가능 (블루투스 비권장) |
| **CONTROL (`F10`)** | `입력 확인 빈도 1000 (1ms)` 또는 `500` | 내장 및 1000Hz 유선 키보드 공통 권장 (`4000`은 체감 이득 대비 발열 증가) |
| **GAME (`F10`)** | `BGA ON` 유지 가능 | Apple VideoToolbox 하드웨어 디코딩으로 GPU 부담 최소화 |

---

## 상세 가이드 (클릭해서 펼치기)

<details>
<summary><b>🍎 macOS 필수 체크 및 게임 중 방해 금지 모드 자동화 (1분 설정)</b></summary>

<br>

- **저전력 모드 OFF**: `시스템 설정 > 배터리`에서 저전력 모드가 켜지면 `ProMotion 120Hz`가 `60Hz`로 내려갑니다.
- **고정 키, 느린 키 OFF**: `시스템 설정 > 손쉬운 사용 > 키보드`에서 꺼 두어야 사이드 트랙(Shift) 연타 시 방해가 없습니다.
- **방해 금지 모드 자동화 (Apple 단축어 연동)**: 플레이 도중 알림 배너가 한 번만 떠도 `Direct` 직결이 풀려 순간 끊김(`+8.3ms`)이 생길 수 있습니다. macOS 기본 **`단축어`** 앱에서 1줄짜리 단축어 2개만 만들어 두면 게임 실행과 종료에 맞춰 자동으로 켜지고 꺼집니다 (`wine` 창으로 전환되어도 풀리지 않습니다).
  1. 이름 `DJMAX 방해금지 켜기` → 액션: **집중 모드 설정** → 방해 금지 모드를 **끌 때까지 켬**
  2. 이름 `DJMAX 방해금지 끄기` → 액션: **집중 모드 설정** → 방해 금지 모드를 **끔**
  3. 런처 고급 설정에서 **`게임 중 방해 금지 모드 자동화 (Apple 단축어 연동)`** 토글을 켭니다.

</details>

<details>
<summary><b>⚙️ 기술 최적화 상세 (커스텀 Wine 패치 4종, MacCoreASIO, CLI 진단 도구)</b></summary>

<br>

#### 커스텀 CrossOver 26.3.0 Wine 패치 (`scripts/patches/`)
- `01-winecoreaudio-lowlatency-period.patch`: 기본 Wine 오디오 버퍼 하한(`5~10ms`)을 `DJMAX_AUDIO_PERIOD_FRAMES`(`0.67~2.67ms`)로 축소
- `02-kernelbase-steam-inproc-gpu.patch`: Steam 원본 수정 없이 `steamwebhelper.exe`에 `--in-process-gpu`를 자동 적용해 DXMT Steam 검은 화면 해결
- `03-mfplat-dxmt-bga-video.patch`: Unity 6 `VideoPlayer`의 `MFCreateDXGIDeviceManager` 경로를 정리해 Apple VideoToolbox 풀컬러 BGA 재생 지원
- `04-winemac-raw-key-fastpath.patch`: 일반 키(`KeyDown`, `KeyUp`) 및 좌/우 Shift(`FlagsChanged`) 직결, 메인 스레드 IME 조회(`ImmProcessKey`) 캐싱, 게임 프로세스 내부 `NSActivityLatencyCritical` 적용

#### `MacCoreASIO` (`driver/maccoreasio/`) 및 `WatchdogGuard`
- CoreAudio 실시간 스레드에 락프리 링버퍼와 원자 시계(seqlock)로 직결하며, Wine 시계(`mach_continuous_time`) 통일, 시작 전 버퍼 사전 충전, 언더런 자동 재동기화를 지원합니다.
- `DJMAX RESPECT V.exe`와 `wineserver`는 Apple Silicon P-코어 최우선(`Tier-0`), `steamwebhelper.exe`는 E-코어로 격리하며, 게임 종료나 비정상 종료 시 macOS 설정을 자동 원상복구합니다.

#### CLI 진단 명령어 (`djmax-cli`)
```bash
CLI="/Applications/DJMAX Launcher.app/Contents/Resources/djmax-cli"

"$CLI" doctor        # 엔진, CoreAudio 지연, SSD 여유 공간, 손쉬운 사용 키 통합 진단
"$CLI" audio-probe   # 현재 오디오 출력 장치의 실제 버퍼 및 스트림 지연(ms) 조회
"$CLI" hud-report    # Metal HUD 활성화 플레이 후 프레임 간격(p50/p95/p99/p99.9/최대) 분석
"$CLI" recover       # 비정상 종료 후 macOS 오디오 및 입력기 설정 수동 원복
```

</details>

<details>
<summary><b>❓ 자주 묻는 질문 (FAQ) 및 완전 삭제 안내</b></summary>

<br>

#### 자주 묻는 질문
- **Q. 왜 전체화면 대신 창모드(`Windowed`)와 수동 주사율 `제한 없음`을 권장하나요?**
  macOS에서 DXMT 주사율 제한을 걸거나 전체화면(또는 화면 위 팝업 창이 겹친 상태)을 쓰면 하드웨어 직결(`Direct`)이 풀리고 합성(`Composited`)으로 바뀌어 표시 지연이 늘어납니다.
- **Q. 오디오 버퍼를 `64 Samples` 대신 `32 Samples`로 낮추면 무조건 더 좋은가요?**
  `64 → 32 Samples` 차이는 `0.67ms`인 반면, 맥북 내장 스피커 자체 DSP 스트림 지연만 `14.38ms`입니다. 평소에는 안정적인 `64 Samples`를 유지하고, 지연을 확 줄이고 싶다면 **3.5mm 유선 이어폰이나 USB DAC** 연결을 먼저 추천합니다. 장치나 버퍼를 바꾼 뒤에는 인게임 판정 타이밍을 한 번 다시 맞춰 주세요.
- **Q. 게임이 비정상 종료돼 입력기나 오디오가 그대로 남았어요.**
  런처를 한 번 다시 열거나 `djmax-cli recover`를 실행하면 자동으로 원래 설정으로 복구됩니다.

#### 완전 삭제 안내
프로그램과 생성된 보틀, 엔진, 설정을 모두 지우려면 아래 두 경로를 삭제하세요.
1. 런처 앱: `/Applications/DJMAX Launcher.app` (및 빌드 폴더의 `dist/DJMAX Launcher.app`)
2. 엔진, 보틀, 설정 폴더: `~/Library/Application Support/DJMAXMac` (외장 SSD에 게임 폴더를 연결했다면 해당 폴더도 별도 정리)

</details>

---

## 라이선스 및 저작권

- 런처 UI, 호스트 최적화 엔진, CLI (`Sources/`, `Tests/`): **MIT License** ([LICENSE](LICENSE))
- Wine 패치 및 `MacCoreASIO` 드라이버 (`scripts/patches/`, `driver/maccoreasio/`): **LGPL-2.1-or-later** ([LICENSE-LGPL-2.1](LICENSE-LGPL-2.1))
- 《DJMAX RESPECT V》 게임 본체 및 리소스에 대한 모든 저작권은 NEOWIZ 및 Rocky Studio에 있습니다.
