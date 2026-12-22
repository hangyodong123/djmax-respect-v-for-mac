# MacCoreASIO (`maccoreasio.dll` + `maccoreasio.so`)

아카라이브 리듬게임 채널 ASIO 가이드(`arca.live/b/mgamm/62927541`)의 **ASIO 초저지연 사운드 세팅**을 macOS에서 가상 케이블이나 `JACK` 없이 네이티브로 구현한 **Wine Builtin ASIO 2.3 COM 드라이버**입니다.

## 주요 특징
1. **`F10 -> SOUND -> ASIO` 네이티브 인식:** `HKLM\Software\ASIO\DJMAX Mac CoreASIO` (`{A7D4E910-44C2-4B9E-9A15-D1AC04EA5100}`)를 등록해 FMOD Studio가 `DJMAX Mac CoreASIO`를 직접 로드합니다.
2. **락프리(Lock-Free) CoreAudio 실시간 스레드 브리지:** macOS CoreAudio 콜백은 `dispatch_semaphore_signal`과 원자적 링버퍼만 사용해 오디오 스레드 블로킹이 없으며, Win32 `THREAD_PRIORITY_TIME_CRITICAL` 스레드가 FMOD의 `bufferSwitchTimeInfo` 콜백을 안전하게 호출합니다.
3. **디스코드·유튜브 동시 재생:** macOS CoreAudio HAL 믹싱을 통해 `64 Samples @ 48,000 Hz` 실측 **`3.58 ms`** 하드웨어 출력 지연을 유지하면서도 다른 앱 소리가 끊기지 않습니다.

## 파일 구성 및 빌드
* `unixlib.h`: Wine PE(`x86_64-windows`) ↔ macOS Unix(`x86_64-unix`) 호출 규약
* `unix_coreaudio.c`: macOS `AudioUnit` (`DefaultOutput`) + `kAudioDevicePropertyBufferFrameSize` 제어 + 락프리 SPSC 링버퍼 (`maccoreasio.so`)
* `maccoreasio.c` / `maccoreasio.spec`: 24슬롯 Win64 `IASIO` COM 인터페이스 구현 (`maccoreasio.dll`)
* `build.sh`: `maccoreasio.so` + `maccoreasio.dll` 빌드 및 엔진 자동 설치 스크립트

```bash
./driver/maccoreasio/build.sh
```
