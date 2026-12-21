# Custom Wine & DXMT Rhythm-Game Patches (Phase 3 Source Build)

이 디렉토리는 Wi-Fi 환경에서 오픈소스 `crossover-sources` (`Wine`, LGPL-2.1) 및 `DXMT` (MIT/LGPL) 소스코드를 클론하여 **디제이맥스 리스펙트 V(DJMAX RESPECT V)** 전용 저지연 커스텀 엔진을 빌드할 때 적용하는 패치와 빌드 명세를 보관합니다.

> **원칙:** 게임 실행 파일(`DJMAX RESPECT V.exe`)이나 안티치트(`XIGNCODE3`)는 일절 수정·우회하지 않으며, 오직 하위 호환 레이어(오디오 버퍼, 키 입력 루프, Metal 스왑체인 프레임 큐)만 튜닝합니다.

## 타겟 패치 목록 (Wi-Fi 소스 빌드용)

1. **`01-winecoreaudio-lowlatency-period.patch` (`dlls/winecoreaudio.drv`)**
   - 기본 Wine CoreAudio 드라이버의 보수적인 기본 주기(period / minimum buffer duration)를 리듬게임용 초저지연 구간(64~128 frames @ 48kHz = 1.33ms ~ 2.67ms)까지 허용하도록 조정하고 환경변수(`DJMAX_AUDIO_PERIOD_FRAMES`)로 런타임 제어 가능하게 확장합니다.

2. **`02-winemac-bypass-ime-gamemode.patch` (`dlls/winemac.drv`)**
   - 환경변수 `DJMAX_RAW_KEY_FASTPATH=1` 활성화 시, 포커스된 풀스크린/테두리 없는 창모드 게임 윈도우에서 Cocoa 텍스트 조합(`NSTextInputClient` / 한글 IME 변환 파이프라인)을 건너뛰고 `keyDown:` / `keyUp:` 스캔코드를 즉시 Wine 서버 이벤트 큐로 직송합니다.

3. **`03-dxmt-frame-latency-tuning.patch` (`DXMT`)**
   - Direct3D 11 스왑체인(`IDXGISwapChain1`) → `CAMetalLayer` 매핑 시 `preferredFrameLatency` 및 `maximumDrawableCount` 기본 상한을 제어하여 트리플 버퍼링에 의한 1~2프레임(8.3~16.6ms @ 120Hz) 렌더링 큐 지연을 최소화합니다.
   - 참고: 순정 `DXMT`에서도 `DXMT_CONFIG="d3d11.preferredMaxFrameRate=120;d3d11.maxFrameLatency=1"` 환경변수를 통해 1차 프레임 지연 단축이 즉시 적용됩니다.
