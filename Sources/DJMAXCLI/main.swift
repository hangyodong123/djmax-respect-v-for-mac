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
            var skipLines = 0
            var lastLines: Int? = nil
            var customPath: String? = nil
            var pidFilter: String? = nil
            let tail = Array(args.dropFirst())
            var i = 0
            while i < tail.count {
                if tail[i] == "--skip", i + 1 < tail.count, let v = Int(tail[i + 1]) {
                    skipLines = max(0, v); i += 2
                } else if tail[i] == "--last", i + 1 < tail.count, let v = Int(tail[i + 1]) {
                    lastLines = max(1, v); i += 2
                } else if tail[i] == "--file", i + 1 < tail.count {
                    customPath = tail[i + 1]; i += 2
                } else if tail[i] == "--pid", i + 1 < tail.count {
                    pidFilter = tail[i + 1]; i += 2
                } else {
                    i += 1
                }
            }
            runHUDReport(
                logPath: customPath ?? LauncherPaths.lastHUDLogURL.path,
                skipLines: skipLines,
                lastLines: lastLines,
                pidFilter: pidFilter
            )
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
                        let boost = BottleManager.boostWineGameProcessPriorityDetailed()
                        boost.logs.forEach { print($0) }
                        let isolator = BottleManager.SteamHelperIsolator(initialPIDs: boost.isolatedHelperPIDs)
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
                    let boost = BottleManager.boostWineGameProcessPriorityDetailed()
                    boost.logs.forEach { print($0) }
                    let isolator = BottleManager.SteamHelperIsolator(initialPIDs: boost.isolatedHelperPIDs)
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

    private static func runHUDReport(logPath: String, skipLines: Int, lastLines: Int?, pidFilter: String?) {
        print("====================================================")
        print("  DJMAX Frame Stability Report (Metal HUD stderr)")
        print("====================================================")
        guard FileManager.default.fileExists(atPath: logPath),
              let content = try? String(contentsOfFile: logPath, encoding: .utf8),
              let report = MetalHUDReportParser.parse(
                text: content,
                skipLeadingLines: skipLines,
                takeLastLines: lastLines,
                pidFilter: pidFilter
              ) else {
            print("분석할 유효한 Metal HUD 로그가 없습니다 (\(logPath)).")
            print("사용법: 런처 고급 설정에서 'Metal Performance HUD 오버레이 표시'를 켜고 플레이한 뒤 실행하세요.")
            print("옵션: djmax-cli hud-report [--skip 앞줄제외] [--last 뒤N줄] [--pid PID] [--file 경로]")
            return
        }

        let holePct = report.expectedFrameSpan > 0
            ? (Double(report.missingFrameHoles) / Double(report.expectedFrameSpan) * 100.0)
            : 0.0
        let p999Text = report.intervalP999Ms.map { String(format: "%.2fms", $0) } ?? "표본 부족 (<1000)"

        print(String(format: "  • 수집 로그 / 표본   : 유효 %d/%d줄 · 관측 %d / 번호 범위 %d",
                     report.validLineCount, report.logLineCount, report.collectedSamples, report.expectedFrameSpan))
        if report.hasMissingSamples {
            print(String(format: "  • 로그 무결성        : 번호 공백 %d개 (%.2f%%, Metal HUD 로깅 누락 가능성 · 화면 드랍과 다름)",
                         report.missingFrameHoles, holePct))
        } else {
            print("  • 로그 무결성        : 번호 공백 0개 (연속 정상)")
        }
        if report.malformedLineCount > 0 || report.sequenceAnomalyCount > 0 || report.hasMixedPIDs {
            var warnings: [String] = []
            if report.malformedLineCount > 0 { warnings.append("손상·헤더전용 줄 \(report.malformedLineCount)개 제외") }
            if report.sequenceAnomalyCount > 0 { warnings.append("프레임 번호 역행·중복 \(report.sequenceAnomalyCount)회") }
            if report.hasMixedPIDs { warnings.append("복수 PID 혼입 (\(report.detectedPIDs.joined(separator: ", "))) -> --pid 지정 권장") }
            print("  • 무결성 경고        : \(warnings.joined(separator: " · "))")
        }
        print(String(format: "  • 평균 FPS           : %.2f FPS", report.averageFPS))
        print(String(format: "  • 프레임 간격 분포   : p50 %.2fms · p95 %.2fms · p99 %.2fms · p99.9 %@ · 최대 %.2fms",
                     report.intervalMedianMs, report.intervalP95Ms, report.intervalP99Ms, p999Text, report.intervalMaxMs))
        print("  • 긴 프레임 이벤트   : >8.33ms \(report.over8_33ms)회 · >12.50ms \(report.over12_50ms)회 · ≥16.67ms \(report.atLeast16_67ms)회 (>16.67ms \(report.over16_67ms)회) · >25.00ms \(report.over25_00ms)회 · >33.33ms \(report.over33_33ms)회")
        print("  • ≥16.67ms 최장 연속 : \(report.longestConsecutive16_67ms)프레임")
        if report.gpuMedianMs > 0 || report.gpuP99Ms > 0 {
            print(String(format: "  • GPU 렌더 시간      : p50 %.2fms · p99 %.2fms", report.gpuMedianMs, report.gpuP99Ms))
        }
        if report.sessionShaderCompileLines > 0 {
            print("  • 세션 전체 셰이더   : 컴파일·파이프라인 로그 \(report.sessionShaderCompileLines)건 (슬라이스 외 전체 세션 기준)")
        }
    }

    private static func printUsage() {
        print("""
        사용법: djmax-cli <명령>
          doctor          엔진·CoreAudio 레이턴시·SSD 여유 공간·손쉬운 사용 키 통합 진단
          audio-probe     현재 맥북 오디오 출력 지연시간(ms) 정밀 측정
          hud-report      Metal HUD stderr 로그 분석 (--skip N --last N --pid PID --file PATH)
          init-bottle     디제이맥스 전용 Wine Bottle + DXMT + ASIO/창모드 레지스트리 생성
          install-steam   Bottle 내부에 정품 Windows Steam 설치 (Wi-Fi 권장)
          launch          저지연 부스터 적용 후 DJMAX RESPECT V 실행 (--steam-only 지원)
          recover         비정상 종료 후 macOS 오디오/입력기 설정 수동 원복
        """)
    }
}
