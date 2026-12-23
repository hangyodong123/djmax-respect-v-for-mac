**🇰🇷 한국어** | [🇺🇸 English](README_EN.md)

# DJMAX Mac Launcher

![DJMAX Mac Launcher 메인 화면](docs/img/launcher-main.png)

Apple Silicon(M1~M4) 맥북에서 [DJMAX RESPECT V](https://store.steampowered.com/app/960170/DJMAX_RESPECT_V/)를 윈도우처럼 쾌적하게 플레이하기 위해 만든 무료 오픈소스 전용 런처입니다.

> [!IMPORTANT]
> 정품 Steam을 통해서만 실행하며, 게임 파일이나 안티치트는 일절 건드리지 않습니다. macOS 시스템 설정과 오픈소스 실행 환경만 최적화합니다.

---

## 기존 맥북 구동 방식(CrossOver, 가상머신)과 무엇이 다른가요?

CrossOver, Sikarugir, Parallels 같은 범용 도구로도 디제이맥스를 켤 수는 있습니다. 하지만 리듬게임은 "켜지느냐"보다 **키음 지연, 노트 낙하의 부드러움, 판정 일관성**이 훨씬 중요합니다. 이 런처는 디제이맥스 한 게임의 플레이 감각에만 집중해 아래 3가지를 직접 최적화했습니다.

| 핵심 요소 | 기존 도구 (CrossOver, Parallels 등) | DJMAX Mac Launcher |
|---|---|---|
| **소리 밀림 (ASIO)** | 키음이 늦게 들리고 곡이 길어지면 박자가 밀리기 쉬움 | 전용 **MacCoreASIO**를 내장해 인게임 사운드 설정에서 바로 선택 가능. 키음 지연을 줄이고 곡 끝까지 싱크 유지 (Discord, YouTube 소리도 함께 재생) |
| **주사율과 노트 낙하** | 알림 팝업, HDR 자동 전환, 배경 영상(BGA) 부하로 노트가 미세하게 끊김 | 화면 끊김 원인을 자동으로 차단하고 **120fps / 240fps**로 부드럽게 구동. 맥북 하드웨어 가속으로 BGA를 켜도 쾌적 |
| **키 입력과 판정** | 한/영 꼬임, 롱노트 끊김, 절전 모드, Steam 백그라운드 부하로 판정이 흔들림 | 일반 키와 좌/우 Shift 입력을 게임으로 바로 전달. 영문 입력기 자동 고정, 절전 방지, Steam 백그라운드 부하 차단까지 자동 적용 |
| **비용과 관리** | 유료 구독이나 복잡한 수동 세팅 필요 | **100% 무료 오픈소스**. 맥북 사양 자동 세팅, 외장 SSD 연결, 게임 종료 후 설정 자동 복구 |

---

## 실제 구동 및 플레이 검증

Apple Silicon 맥북에서 직접 연속 플레이하며 검증한 결과입니다.

![실제 맥북 인게임 플레이 데모](docs/img/gameplay-demo.gif)

| Cross Destiny (feat. Moreen) (4B SC 5) | Tok! Tok! Tok! (Lena) (4B SC 4) |
|---|---|
| ![Cross Destiny 4B SC 100.00% PERFECT PLAY](docs/img/result-cross-destiny-pp.jpg) | ![Tok! Tok! Tok! 4B SC 99.98% MAX COMBO](docs/img/ingame-result-9998.jpg) |

| Cattleya (4B SC 13) | Eternal Devotion (4B SC 12) |
|---|---|
| ![Cattleya 4B SC 13 99.29% MAX COMBO](docs/img/result-cattleya.jpg) | ![Eternal Devotion 4B SC 12 99.57% MAX COMBO](docs/img/result-eternal-devotion.jpg) |

| Eternalize (4B SC 10) | Sync-Holic (feat. VOYOON) (4B SC 8) |
|---|---|
| ![Eternalize 4B SC 10 99.90% MAX COMBO](docs/img/result-eternalize.jpg) | ![Sync-Holic 4B SC 8 99.90% MAX COMBO](docs/img/result-sync-holic.jpg) |

- **테스트 기기**: MacBook Pro (Apple M4 Pro, 48GB)
- **런처 설정**: 자동 최적 모드 (오디오 64 Samples, 주사율 제한 없음, 다른 앱 창 숨기기, 방해 금지 모드 자동화)
- **인게임 설정**: 창모드 1800 × 1013, 240 fps, 계단현상 방지 Off, MacCoreASIO 64, 입력 확인 빈도 1000, BGA OFF, 판정 타이밍 2
- **42분 연속 플레이 측정**: 240 fps 연주 구간 내내 평균 **239.8 ~ 240.0 FPS**로 흔들림 없이 유지되었고, 연주 중 체감 끊김이나 장시간 발열 저하도 없었습니다.
- **판정 검증**: 4B SC `100.00% PERFECT PLAY`부터 고난도 SC 12~13 패턴 `MAX COMBO`까지 안정적으로 기록했습니다.

---

## 설치 및 빠른 시작

**지원 환경**: Apple Silicon 맥 (M1 ~ M4), macOS 14.0+, 정품 Steam DJMAX RESPECT V

### 방법 1. 원클릭 앱 설치 (추천, 터미널 빌드 불필요)

1. [GitHub Releases](https://github.com/hangyodong123/djmax-respect-v-for-mac/releases/latest)에서 **DJMAX-Launcher-v0.1.0.dmg** 파일을 내려받습니다.
2. DMG를 열어 **DJMAX Launcher.app**을 **Applications(응용 프로그램)** 폴더로 드래그합니다.
3. 앱을 실행한 뒤 화면의 버튼만 순서대로 누르면 끝납니다.
   - **1단계: 원클릭 엔진 설치** (검증된 커스텀 Wine + DXMT + MacCoreASIO 엔진 자동 다운로드)
   - **2단계: 원클릭 Steam 설치** → **Steam 열기**로 로그인 및 게임 설치
   - **DJMAX RESPECT V 실행**

> [!NOTE]
> 무료 오픈소스 앱이라 Apple 유료 개발자 서명이 없습니다. 처음 켤 때 macOS 보안 경고가 뜨면 **시스템 설정 > 개인정보 보호 및 보안 > 확인 없이 열기**를 누르거나, 터미널에 아래 한 줄만 입력해 주세요.
> ```bash
> xattr -cr "/Applications/DJMAX Launcher.app"
> ```

> [!TIP]
> 내장 SSD 용량이 부족하면 런처의 **저장 폴더 변경 (외장 SSD)...** 버튼으로 게임 폴더만 외장 SSD에 연결해 쓸 수 있습니다.

<details>
<summary><b>🛠 방법 2. 소스 코드에서 직접 빌드하기 (개발자용, Homebrew 필요)</b></summary>

<br>

```bash
# 1. 저장소 내려받기 및 런처 앱 설치
git clone https://github.com/hangyodong123/djmax-respect-v-for-mac.git
cd djmax-respect-v-for-mac
chmod +x scripts/package-app.sh scripts/install-engine.sh scripts/build-custom-engine.sh
./scripts/package-app.sh
cp -R "dist/DJMAX Launcher.app" "/Applications/DJMAX Launcher.app"

# 2. 검증된 기본 실행 환경 설치 (Wine Staging 11.23 + DXMT v0.81, ~250 MB)
./scripts/install-engine.sh

# 3. 디제이맥스 전용 저지연 엔진 빌드 (약 5분)
./scripts/build-custom-engine.sh
```

</details>

---

## 핵심 권장 세팅

42분 연속 실전 플레이에서 가장 쾌적했던 조합입니다. 런처 우측 상단의 **인게임 권장 세팅** 버튼에서도 언제든 확인할 수 있습니다.

| 구분 | 권장 설정 | 비고 |
|---|---|---|
| **런처 모드** | `자동 최적 모드 (권장)` | 오디오 64 Samples, 주사율 제한 없음, 다른 앱 창 숨기기 자동 적용 |
| **DISPLAY (F10)** | `Windowed`, `1800 × 1013`, 계단현상 방지 `Off`, `240 fps` | 창모드 권장 (`240 fps` 가장 부드러움 / 발열을 줄이려면 `120 fps`) |
| **SOUND (F10)** | `[ASIO] DJMAX Mac CoreASIO`, 오디오 버퍼 `최소(64)` | 백그라운드 소리 `OFF`. 유선 이어폰이나 오디오 인터페이스 우선 권장 (내장 스피커 가능) |
| **CONTROL (F10)** | `입력 확인 빈도 1000 (1ms)`, 진동 `OFF` | 내장 및 유선 키보드 공통 권장 (`4000`은 체감 차이 대비 발열만 증가) |
| **GAME (F10)** | `BGA OFF` (또는 `ON`), 오프닝 영상 `OFF`, **판정 타이밍 조절 `2`**, 노트 출력 타이밍 `0ms` | 포커스 아웃 자동 PAUSE `ON`. 판정 타이밍(`2`)은 사용 중인 스피커나 이어폰에 맞춰 미세 조정 |

<details>
<summary><b>📸 실제 쾌적 구동 인게임 세팅 스크린샷 보기 (DISPLAY / GAME / SOUND / CONTROL)</b></summary>

<br>

| DISPLAY SETTING | GAME SETTING |
|---|---|
| ![DISPLAY SETTING](docs/img/setting-display.jpg) | ![GAME SETTING](docs/img/setting-game.jpg) |

| SOUND SETTING | CONTROL SETTING |
|---|---|
| ![SOUND SETTING](docs/img/setting-sound.jpg) | ![CONTROL SETTING](docs/img/setting-control.jpg) |

</details>

---

## 상세 가이드 (클릭해서 펼치기)

<details>
<summary><b>🍎 macOS 필수 체크 및 게임 중 방해 금지 모드 자동화 (1분 설정)</b></summary>

<br>

- **저전력 모드 OFF**: `시스템 설정 > 배터리`에서 저전력 모드가 켜지면 120Hz 화면이 60Hz로 내려갑니다.
- **고정 키, 느린 키 OFF**: `시스템 설정 > 손쉬운 사용 > 키보드`에서 꺼 두어야 사이드 트랙(Shift) 연타 시 방해가 없습니다.
- **방해 금지 모드 자동화 (Apple 단축어 연동)**: 플레이 도중 알림 배너가 한 번만 떠도 화면이 순간 끊길 수 있습니다. macOS 기본 **단축어** 앱에서 1줄짜리 단축어 2개만 만들어 두면 게임 실행과 종료에 맞춰 자동으로 켜지고 꺼집니다.
  1. 이름 `DJMAX 방해금지 켜기` → 액션: **집중 모드 설정** → 방해 금지 모드를 **끌 때까지 켬**
  2. 이름 `DJMAX 방해금지 끄기` → 액션: **집중 모드 설정** → 방해 금지 모드를 **끔**
  3. 런처 고급 설정에서 **게임 중 방해 금지 모드 자동화 (Apple 단축어 연동)** 토글을 켭니다.

</details>

<details>
<summary><b>⚙️ 개발자용 기술 최적화 상세 (Wine 패치 4종, MacCoreASIO, CLI 진단 도구)</b></summary>

<br>

#### 커스텀 CrossOver 26.3.0 Wine 패치 (`scripts/patches/`)
- `01-winecoreaudio-lowlatency-period.patch`: 기본 Wine 오디오 버퍼 하한(`5~10ms`)을 `DJMAX_AUDIO_PERIOD_FRAMES`(`0.67~2.67ms`)로 축소
- `02-kernelbase-steam-inproc-gpu.patch`: Steam 원본 수정 없이 `steamwebhelper.exe`에 `--in-process-gpu`를 자동 적용해 DXMT Steam 검은 화면 해결
- `03-mfplat-dxmt-bga-video.patch`: Unity 6 `VideoPlayer`의 `MFCreateDXGIDeviceManager` 경로를 정리해 Apple VideoToolbox 풀컬러 BGA 재생 지원 (`GPU < 1ms`)
- `04-winemac-raw-key-fastpath.patch`: 일반 키(`KeyDown`, `KeyUp`) 및 좌/우 Shift(`FlagsChanged`) 직결, 메인 스레드 IME 조회(`ImmProcessKey`) 캐싱, 게임 프로세스 내부 `NSActivityLatencyCritical` 적용

#### 화면 및 오디오 세부 제어 (`MacCoreASIO`, `DXMT`, `WatchdogGuard`)
- **DXMT 화면 직결**: `d3d11.preferredMaxFrameRate=0`과 `dxgi.forceSDR=True`를 명시 적용해 프레임 상한 대기와 HDR 화면 합성을 차단하고 Metal `Direct` 출력을 유지합니다.
- **MacCoreASIO (`driver/maccoreasio/`)**: CoreAudio 실시간 스레드에 락프리 링버퍼와 원자 시계(seqlock)로 직결하며, Wine 시계(`mach_continuous_time`) 통일, 시작 전 버퍼 사전 충전, 언더런 자동 재동기화를 지원합니다.
- **프로세스 격리 및 자동 복구 (`WatchdogGuard`)**: `DJMAX RESPECT V.exe`와 `wineserver`는 Apple Silicon P-코어 최우선(`Tier-0`), `steamwebhelper.exe`는 E-코어로 격리하며, 게임 종료나 비정상 종료 시 macOS 설정을 자동 원상복구합니다.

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
- **Q. 왜 전체화면 대신 창모드와 주사율 제한 없음을 권장하나요?**
  macOS에서는 게임 외부에서 프레임 상한을 걸거나 화면 위에 다른 창이 겹치면 화면 표시가 한 박자 늦어집니다. 창모드에 주사율 제한을 풀고 배경 창을 숨기는 조합이 가장 반응이 빠르고 끊김이 적었습니다.
- **Q. 오디오 버퍼를 64 대신 32로 낮추면 무조건 더 좋은가요?**
  64와 32의 차이는 0.7ms 미만이라 체감이 거의 없고, 맥북 내장 스피커 자체의 소리 지연이 훨씬 큽니다. 평소에는 안정적인 64를 유지하고, 키음 지연을 확실히 줄이고 싶다면 **3.5mm 유선 이어폰이나 오디오 인터페이스** 연결을 먼저 추천합니다. 장치나 버퍼를 바꾼 뒤에는 인게임 판정 타이밍을 한 번 다시 맞춰 주세요.
- **Q. 게임이 비정상 종료돼 입력기나 오디오가 그대로 남았어요.**
  런처를 한 번 다시 열거나 `djmax-cli recover`를 실행하면 원래 macOS 설정으로 자동 복구됩니다.

#### 완전 삭제 안내
프로그램과 생성된 보틀, 엔진, 설정을 모두 지우려면 아래 두 경로를 삭제하세요.
1. 런처 앱: `/Applications/DJMAX Launcher.app` (및 빌드 폴더의 `dist/DJMAX Launcher.app`)
2. 엔진, 보틀, 설정 폴더: `~/Library/Application Support/DJMAXMac` (외장 SSD에 게임 폴더를 연결했다면 해당 폴더도 별도 정리)

</details>

---

## 버그 제보 및 기여

사용 중 문제가 생기거나 개선 아이디어가 있다면 언제든 [Issues](https://github.com/hangyodong123/djmax-respect-v-for-mac/issues)나 [Pull Requests](https://github.com/hangyodong123/djmax-respect-v-for-mac/pulls)로 남겨 주세요. 확인 후 반영하고 수정하겠습니다.

---

## 라이선스 및 저작권

- 런처 UI, 호스트 최적화 엔진, CLI (`Sources/`, `Tests/`): **MIT License** ([LICENSE](LICENSE))
- Wine 패치 및 `MacCoreASIO` 드라이버 (`scripts/patches/`, `driver/maccoreasio/`): **LGPL-2.1-or-later** ([LICENSE-LGPL-2.1](LICENSE-LGPL-2.1))
- 《DJMAX RESPECT V》 게임 본체 및 리소스에 대한 모든 저작권은 NEOWIZ 및 Rocky Studio에 있습니다.
- 이 프로젝트는 비공식 오픈소스 프로젝트이며 NEOWIZ, Rocky Studio, CodeWeavers, Valve, Steinberg와 아무런 제휴나 공식 관계가 없습니다. 본문에 언급된 모든 제품명과 상표는 각 권리자의 자산입니다.
