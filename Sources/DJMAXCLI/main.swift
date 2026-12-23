import Foundation
import DJMAXCore

@main
struct DJMAXCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        let subcommand = args.first ?? "doctor"

        switch subcommand {
        case "doctor":
            runDoctor()
        case "audio-probe":
            runAudioProbe()
        case "init-bottle":
            runInitBottle()
        case "recover":
            let logs = WatchdogGuard.recoverIfNeeded()
            if logs.isEmpty {
                print("복구할 이전 세션 변경 사항이 없습니다 (정상 상태).")
            } else {
                logs.forEach { print($0) }
            }
        case "install-steam":
            await runInstallSteam()
        case "launch":
            let steamOnly = args.contains("--steam-only")
            await runLaunch(steamOnly: steamOnly)
        case "hud-report":
            let minutes = args.dropFirst().first.flatMap { Int($0) } ?? 5
            runHUDReport(lastMinutes: max(1, min(minutes, 60)))
        default:
            printUsage()
        }
    }

    private static func runDoctor() {
        print("====================================================")
        print("  DJMAX-Mac Low-Latency Environment Doctor")
        print("====================================================")

        let hw = HardwareDetector.detectHeadless()
        print("\n[0] 자동 감지된 맥 하드웨어")
        print("  • 시스템 요약        : \(hw.summaryText)")
        print("  • 저전력 모드        : \(hw.isLowPowerMode ? "ON (자동 최적 시 60Hz · 128 Samples로 조정)" : "OFF (120Hz · 64 Samples 최대 성능)")")

        let engine = EngineManager.inspectStatus()
        print("\n[1] 구동 엔진 상태")
        print("  • Rosetta 2          : \(engine.rosettaInstalled ? "설치됨 (OK)" : "미설치")")
        print("  • Baseline Wine      : \(engine.baselineWineAvailable ? (engine.baselineWineVersion ?? "설치됨") : "미설치")")
        print("  • DJMAX Custom Wine  : \(engine.patchedWineAvailable ? "설치됨" : "미빌드 (Wi-Fi 소스 빌드 대기)")")
        print("  • DXMT (D3D11->Metal): \(engine.dxmtAvailable ? "\(engine.dxmtVersion ?? "설치됨") (winemetal 통합: \(engine.winemetalIntegrated ? "OK" : "No"))" : "미설치")")

        print("\n[2] CoreAudio 실시간 사운드 파이프라인 측정")
        runAudioProbe()

        print("\n[3] 스토리지 볼륨 및 여유 공간 (디제이맥스 권장 120 GiB)")
        for vol in BottleManager.detectStorageVolumes() {
            let badge = vol.hasEnoughSpaceForDJMAX ? "충분" : "주의(용량 부족)"
            print(String(format: "  • %-26@ : %.1f GiB 여유 [%@] (%@)",
                         vol.name as NSString,
                         vol.availableGiB,
                         badge,
                         vol.path))
        }

        print("\n[4] 현재 런처 설정 프로파일")
        let cfg = LauncherPaths.loadConfig()
        print("  • 오디오 백엔드      : \(cfg.audioBackend.displayName)")
        print("  • 버퍼 프리셋        : \(cfg.latencyPreset.displayName)")
        let hzLabel = cfg.targetRefreshRate > 0 ? "\(cfg.targetRefreshRate) Hz" : "제한 없음"
        print("  • 주사율 페이싱      : \(hzLabel) (DXMT_CONFIG=\"\(cfg.buildDXMTConfigString())\")")
        print("  • BGA 하드웨어 가속  : \(cfg.hardwareBGADecoding ? "ON (Apple VideoToolbox 저전력)" : "OFF")")
        print("  • Steam 경량 모드    : \(cfg.lightweightSteamMode ? "ON (백그라운드 발열 억제)" : "OFF")")
        print("  • 키보드 입력 소스   : 현재 \(InputOptimizer.currentInputSourceID() ?? "unknown") (게임 시 ABC 자동 잠금: \(cfg.lockASCIIInputSource ? "ON" : "OFF"))")
        let access = InputOptimizer.detectAccessibilityKeyInterference()
        let accessStatus = (access.stickyKeys || access.slowKeys)
            ? "주의 (\(access.stickyKeys ? "고정 키 ON" : "")\(access.stickyKeys && access.slowKeys ? ", " : "")\(access.slowKeys ? "느린 키 ON" : ""))"
            : "정상 (고정 키·느린 키 OFF)"
        print("  • 손쉬운 사용 키 간섭: \(accessStatus)")
    }

    private static func runAudioProbe() {
        do {
            let audio = try AudioOptimizer.probeDefaultOutputDevice()
            print("  • 출력 장치          : \(audio.deviceName) [\(audio.transportType)]")
            print(String(format: "  • 현재 샘플레이트    : %.0f Hz %@", audio.sampleRateHz, audio.isNative48kHz ? "(48kHz 원음 직결 · 리샘플링 0ms)" : "(게임 시 48,000Hz 자동 전환 대상)"))
            print("  • 현재 I/O 버퍼 크기 : \(audio.bufferFrameSize) Samples (지원 범위: \(audio.minBufferFrameSize)~\(audio.maxBufferFrameSize))")
            print(String(format: "  • I/O 버퍼 지연      : %.2f ms", audio.ioBufferLatencyMs))
            print(String(format: "  • 총 하드웨어 출력지연: %.2f ms (장치 %u + 스트림 %u + 안전오프셋 %u + 버퍼 %u frames)",
                         audio.totalEstimatedLatencyMs,
                         audio.deviceLatencyFrames,
                         audio.streamLatencyFrames,
                         audio.safetyOffsetFrames,
                         audio.bufferFrameSize))
            if audio.isBluetooth {
                print("  ⚠️ 경고: 현재 블루투스 오디오 장치입니다! 무선 코덱 지연(80~200ms)이 발생하므로 맥북 내장 스피커나 유선 이어폰/DAC을 사용해 주세요.")
            }
        } catch {
            print("  • 오디오 조회 실패   : \(error.localizedDescription)")
        }
    }

    private static func runInitBottle() {
        let cfg = LauncherPaths.loadConfig()
        do {
            let logs = try BottleManager.provisionBottle(config: cfg)
            logs.forEach { print($0) }
        } catch {
            print("오류: \(error.localizedDescription)")
            exit(1)
        }
    }

    private static func runInstallSteam() async {
        let cfg = LauncherPaths.loadConfig()
        do {
            let logs = try await BottleManager.downloadAndInstallSteam(config: cfg)
            logs.forEach { print($0) }
        } catch {
            print("오류: \(error.localizedDescription)")
            exit(1)
        }
    }

    private static func runLaunch(steamOnly: Bool) async {
        let cfg = LauncherPaths.loadConfig()
        var activity: NSObjectProtocol?
        if !steamOnly {
            if cfg.engineTrack == .stockBaseline || !cfg.rawKeyFastpath {
                activity = InputOptimizer.beginLatencyCriticalActivity()
            }
            let optLogs = WatchdogGuard.applySessionOptimizations(config: cfg)
            optLogs.forEach { print($0) }
        }

        do {
            let proc = try BottleManager.launchDJMAX(config: cfg, launchSteamOnly: steamOnly)
            print("[Launch] 실행됨 (PID \(proc.processIdentifier))...")
            if steamOnly {
                while proc.isRunning || BottleManager.isProcessRunning(matching: "steam.exe") {
                    if let directGamePID = BottleManager.matchingProcessIDs(matching: "DJMAX RESPECT V.exe").first {
                        print("[Launch] Steam 내부 실행 감지 (PID \(directGamePID)) -> 저지연 부스터 적용")
                        WatchdogGuard.applySessionOptimizations(config: cfg).forEach { print($0) }
                        BottleManager.boostWineGameProcessPriority().forEach { print($0) }
                        let isolator = BottleManager.SteamHelperIsolator(
                            initialPIDs: BottleManager.matchingProcessIDs(matching: "steamwebhelper.exe")
                        )
                        await BottleManager.waitForProcessExit(pid: directGamePID, periodicIntervalSeconds: 20.0) {
                            _ = isolator.isolateNewlySpawned()
                        }
                        WatchdogGuard.recoverIfNeeded().forEach { print($0) }
                        BottleManager.restoreSteamWebHelperPriority()
                        continue
                    }
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                }
            } else {
                var gamePID: Int32?
                for _ in 0..<120 {
                    if let pid = BottleManager.matchingProcessIDs(matching: "DJMAX RESPECT V.exe").first {
                        gamePID = pid
                        break
                    }
                    if !proc.isRunning && !BottleManager.isProcessRunning(matching: "steam.exe") {
                        break
                    }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                if let pid = gamePID {
                    BottleManager.boostWineGameProcessPriority().forEach { print($0) }
                    let isolator = BottleManager.SteamHelperIsolator(
                        initialPIDs: BottleManager.matchingProcessIDs(matching: "steamwebhelper.exe")
                    )
                    await BottleManager.waitForProcessExit(pid: pid, periodicIntervalSeconds: 20.0) {
                        _ = isolator.isolateNewlySpawned()
                    }
                } else {
                    proc.waitUntilExit()
                }
            }
        } catch {
            print("오류: \(error.localizedDescription)")
        }

        if !steamOnly {
            let restoreLogs = WatchdogGuard.recoverIfNeeded()
            restoreLogs.forEach { print($0) }
            BottleManager.restoreSteamWebHelperPriority()
            BottleManager.cleanupOrphanedWineDevices()
            if let activity {
                InputOptimizer.endLatencyCriticalActivity(activity)
            }
        }
    }

    private static func runHUDReport(lastMinutes: Int) {
        print("====================================================")
        print("  DJMAX-Mac Metal HUD Frame Stability Report (최근 \(lastMinutes)분)")
        print("====================================================")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        proc.arguments = [
            "show",
            "--last", "\(lastMinutes)m",
            "--style", "compact",
            "--info",
            "--predicate", "process == \"wine\" AND (eventMessage CONTAINS \"FPS\" OR eventMessage CONTAINS \"frame-interval\" OR eventMessage CONTAINS \"ms\" OR subsystem CONTAINS \"Metal\")"
        ]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let output = String(data: data, encoding: .utf8) ?? ""
            let lines = output.split(whereSeparator: \.isNewline).map(String.init)

            var fpsValues: [Double] = []
            var intervalValues: [Double] = []
            var gpuValues: [Double] = []
            var directCount = 0
            var compositedCount = 0

            let fpsRegex = try? NSRegularExpression(pattern: #"FPS[:=\s]+([0-9]+(?:\.[0-9]+)?)"#, options: [.caseInsensitive])
            let intRegex = try? NSRegularExpression(pattern: #"(?:frame[- ]?interval|interval)[:=\s]+([0-9]+(?:\.[0-9]+)?)\s*ms"#, options: [.caseInsensitive])
            let gpuRegex = try? NSRegularExpression(pattern: #"GPU[:=\s]+([0-9]+(?:\.[0-9]+)?)\s*ms"#, options: [.caseInsensitive])

            func firstMatch(_ regex: NSRegularExpression?, in s: String) -> Double? {
                guard let regex else { return nil }
                let range = NSRange(s.startIndex..., in: s)
                guard let m = regex.firstMatch(in: s, range: range),
                      let r = Range(m.range(at: 1), in: s) else { return nil }
                return Double(s[r])
            }

            for line in lines {
                if let v = firstMatch(fpsRegex, in: line), v > 1.0 && v < 1000.0 { fpsValues.append(v) }
                if let v = firstMatch(intRegex, in: line), v > 0.1 && v < 500.0 { intervalValues.append(v) }
                if let v = firstMatch(gpuRegex, in: line), v > 0.01 && v < 200.0 { gpuValues.append(v) }
                if line.localizedCaseInsensitiveContains("Direct") { directCount += 1 }
                if line.localizedCaseInsensitiveContains("Composited") { compositedCount += 1 }
            }

            if fpsValues.isEmpty && intervalValues.isEmpty {
                print("최근 \(lastMinutes)분간 수집된 Metal HUD 로그가 없습니다.")
                print("팁: 런처 고급 설정에서 'Metal Performance HUD 오버레이 표시'를 켠 상태로 한 판 플레이한 뒤 다시 실행하세요.")
                return
            }

            if !fpsValues.isEmpty {
                let sorted = fpsValues.sorted()
                let mean = sorted.reduce(0, +) / Double(sorted.count)
                print(String(format: "  • FPS 샘플 (%d개)    : 평균 %.2f · p01 %.2f · 최저 %.2f · 최고 %.2f",
                             sorted.count, mean, sorted[max(0, Int(Double(sorted.count) * 0.01))], sorted.first ?? 0, sorted.last ?? 0))
            }
            if !intervalValues.isEmpty {
                let sorted = intervalValues.sorted()
                let mean = sorted.reduce(0, +) / Double(sorted.count)
                let p50 = sorted[sorted.count / 2]
                let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
                let p99 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.99))]
                let over16 = sorted.filter { $0 >= 16.67 }.count
                print(String(format: "  • 프레임 간격 (%d개) : 평균 %.2fms · p50 %.2fms · p95 %.2fms · p99 %.2fms · 최대 %.2fms",
                             sorted.count, mean, p50, p95, p99, sorted.last ?? 0))
                print("  • 16.67ms 이상 끊김  : \(over16)회")
            }
            if !gpuValues.isEmpty {
                let sorted = gpuValues.sorted()
                let mean = sorted.reduce(0, +) / Double(sorted.count)
                let p99 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.99))]
                print(String(format: "  • GPU 렌더 시간      : 평균 %.2fms · p99 %.2fms", mean, p99))
            }
            if directCount > 0 || compositedCount > 0 {
                print("  • 디스플레이 경로    : Direct \(directCount)회 · Composited \(compositedCount)회")
            }
        } catch {
            print("Metal HUD 로그 조회 실패: \(error.localizedDescription)")
        }
    }

    private static func printUsage() {
        print("""
        사용법: djmax-cli <명령>
          doctor          엔진·CoreAudio 레이턴시·SSD 여유 공간·손쉬운 사용 키 통합 진단
          audio-probe     현재 맥북 오디오 출력 지연시간(ms) 정밀 측정
          hud-report [분] Metal HUD 활성화 플레이 후 프레임 간격(p99/끊김) 요약 리포트
          init-bottle     디제이맥스 전용 Wine Bottle + DXMT + ASIO/창모드 레지스트리 생성
          install-steam   Bottle 내부에 정품 Windows Steam 설치 (Wi-Fi 권장)
          launch          저지연 부스터 적용 후 DJMAX RESPECT V 실행 (--steam-only 지원)
          recover         비정상 종료 후 macOS 오디오/입력기 설정 수동 원복
        """)
    }
}
