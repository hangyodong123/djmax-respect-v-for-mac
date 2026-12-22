# Custom Wine Patches (CrossOver 26.3.0 Open-Source Base, LGPL-2.1)

이 디렉토리는 `./scripts/build-custom-engine.sh`가 오픈소스 `crossover-sources-26.3.0.tar.gz` (`Wine 11.0` + MSync)를 빌드할 때 적용하는 4개의 검증된 패치를 보관합니다.

> **원칙:** 게임 실행 파일(`DJMAX RESPECT V.exe`)이나 안티치트 모듈은 일절 수정하지 않으며, 오직 오픈소스 Wine 계층만 최적화합니다.

## 적용 패치 목록

1. **`01-winecoreaudio-lowlatency-period.patch` (`dlls/winecoreaudio.drv/coreaudio.c`)**
   - 순정 Wine/CrossOver의 고정 `def_period = 10ms` / `min_period = 5ms` 하한을 환경변수 `DJMAX_AUDIO_PERIOD_FRAMES`(32 / 64 / 128 frames @ 48kHz = 0.67ms ~ 2.67ms)로 낮추고, CoreAudio HAL 버퍼 크기(`kAudioDevicePropertyBufferFrameSize`)를 직접 요청합니다.

2. **`02-kernelbase-steam-inproc-gpu.patch` (`dlls/kernelbase/process.c`)**
   - DXMT는 별도 GPU 프로세스의 cross-process DXGI 스왑체인을 지원하지 않아 Steam 로그인 창이 검은 화면으로 출력됩니다.
   - `DJMAX_STEAM_INPROC_GPU=1`이 설정된 경우 `CreateProcessInternalW`가 `steamwebhelper.exe` 실행 인자에 `--in-process-gpu --no-sandbox`를 자동 추가해, Steam 원본 파일을 전혀 건드리지 않고 Metal 렌더링을 정상화합니다.

3. **`03-mfplat-dxmt-bga-video.patch` (`dlls/mfplat/main.c`)**
   - Unity 6 `WindowsVideoMedia`가 `MFCreateDXGIDeviceManager`를 통해 DXMT 미구현 API(`IDXGIResource::GetSharedHandle`)를 호출하며 BGA 영상이 검게 나오는 문제를 해결합니다.
   - `WINE_DO_NOT_CREATE_DXGI_DEVICE_MANAGER=1` 활성화 시 `E_NOTIMPL`을 반환해, Unity `VideoPlayer`가 Apple VideoToolbox(`vtdec_hw`) + `winegstreamer` RGB32 텍스처 업로드 경로로 자동 전환되어 풀컬러 BGA를 재생하게 합니다.

4. **`04-winemac-raw-key-fastpath.patch` (`dlls/winemac.drv/cocoa_app.m`, `cocoa_event.m`)**
   - `DJMAX_RAW_KEY_FASTPATH=1` 활성화 시 일반 키 입력(`KeyDown` / `KeyUp`)과 좌·우 Shift 사이드 트랙(`FlagsChanged`)을 `-[NSApplication sendEvent:]` 메뉴·리스폰더 탐색 없이 `WineWindow`로 직결합니다. (`Cmd` 단축키와 한글 IME 입력 시에는 기존 경로 유지)
   - 매 키 입력마다 Wine 입력 스레드를 Cocoa 메인 스레드에 동기 블로킹시키던 `macdrv_using_input_method()`의 `OnMainThread` + `TISCreateInputSourceList` 호출을 입력기 변경 알림 기반 원자 캐시로 대체하고, `WineEventQueue`의 매 키 입력 `NSIndexSet` 객체 할당을 제거합니다.
   - Wine 게임 프로세스 내부에서 `NSActivityUserInitiated | NSActivityLatencyCritical`을 직접 활성화해 macOS App Nap과 타이머 병합(Timer Coalescing)을 해제합니다.
