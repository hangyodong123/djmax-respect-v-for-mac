# MacCoreASIO (`maccoreasio.dll` + `maccoreasio.so`)

아카라이브 리듬게임 채널 ASIO 가이드(`arca.live/b/mgamm/62927541`)의 **ASIO 초저지연 사운드 세팅**을 macOS에서 별도의 가상 케이블(`Hi-Fi Cable`, `ASIO Bridge`)이나 `JACK` 서버 없이 네이티브로 구현하기 위한 **DJMAX-Mac 전용 CoreAudio 직결 ASIO 드라이버**입니다.

## 왜 필요한가요?
1. **Windows용 `ASIO4ALL`의 Wine 작동 불가 해결:** `ASIO4ALL`은 Windows 커널 오디오(`ksuser` / WDM Kernel Streaming)에 직접 접근하기 때문에 맥(CrossOver/Wine)에 설치해도 장치를 잡지 못해 소리가 나지 않습니다.
2. **디제이맥스 `[F10] -> [SOUND]` 네이티브 ASIO 직결:** 디제이맥스의 사운드 엔진(FMOD)은 레지스트리(`HKLM\Software\ASIO\DJMAX Mac CoreASIO`)에 등록된 COM `IASIO` 드라이버를 공식 인식합니다.
3. **디스코드·유튜브·녹화 동시 재생 가능:** Windows에서 `ASIO4ALL` 단독 모드를 켜면 사운드카드를 독점해 디스코드나 브라우저 소리가 먹통이 되지만, macOS의 **CoreAudio HAL**은 커널 레벨에서 32~64 프레임(0.67ms ~ 1.33ms @ 48kHz) 실시간 믹싱을 지원하므로 **초저지연 ASIO 판정과 디스코드/유튜브 사운드를 동시에** 누릴 수 있습니다.

## 구조
* `unixlib.h`: Wine PE(`x86_64-windows`) ↔ macOS Unix(`x86_64-unix` / `arm64-unix`) 간 호출 규약 정의
* `unix_coreaudio.c`: macOS `AudioUnit` (`DefaultOutput` / `HALOutput`) + `kAudioDevicePropertyBufferFrameSize` 제어(32 / 64 / 128 샘플) + Lock-Free SPSC 링버퍼 백엔드 (실제 로컬 Clang으로 즉시 컴파일·검증 가능!)
* Wi-Fi 환경에서 Wine SDK (`winegcc` + `x86_64-w64-mingw32-gcc`) 설치 후 PE COM 래퍼와 링크하면 `<wine>/lib/wine/`에 장착되며, 런처가 자동으로 `HKLM\Software\ASIO\DJMAX Mac CoreASIO` 레지스트리를 등록합니다.
