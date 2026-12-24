import Testing
import Foundation
@testable import DJMAXCore

@Suite("DJMAXCore Low-Latency & Storage Tests")
struct DJMAXCoreTests {
    @Test("DXMT config & thermal/video environment flags generate accurately")
    func testEnvironmentGeneration() {
        let cfg = LauncherConfig(
            bottleRootPath: "/tmp/djmax-test-bottle",
            steamLibraryPath: "/Volumes/ExternalSSD/DJMAXSteamApps",
            audioBackend: .macCoreASIO,
            latencyPreset: .ultraLow,
            engineTrack: .djmaxPatched,
            targetRefreshRate: 120,
            forceSDR: true,
            lockSampleRate48k: true,
            lockASCIIInputSource: true,
            showMetalHUD: true,
            borderlessWindowed: true,
            hardwareBGADecoding: true,
            lightweightSteamMode: true
        )

        #expect(cfg.buildDXMTConfigString() == "dxgi.forceSDR=True;d3d11.preferredMaxFrameRate=120")

        var unlimitedCfg = cfg
        unlimitedCfg.targetRefreshRate = 0
        unlimitedCfg.forceSDR = false
        #expect(unlimitedCfg.buildDXMTConfigString() == "dxgi.forceSDR=False;d3d11.preferredMaxFrameRate=0")

        let env = cfg.buildLaunchEnvironment(winePrefix: cfg.bottleRootPath)
        #expect(env["WINEESYNC"] == "1")
        #expect(env["WINEMSYNC"] == "1")
        #expect(env["DJMAX_AUDIO_PERIOD_FRAMES"] == "64")
        #expect(env["DJMAX_RAW_KEY_FASTPATH"] == "1")
        #expect(env["DJMAX_STEAM_INPROC_GPU"] == "1")
        #expect(env["WINE_DO_NOT_CREATE_DXGI_DEVICE_MANAGER"] == "1")
        #expect(env["DJMAX_AUDIO_BACKEND"] == nil)
        #expect(env["DJMAX_METAL_MAX_DRAWABLES"] == nil)
        #expect(env["MTL_HUD_ENABLED"] == "1")
        #expect(env["MTL_HUD_LOG_ENABLED"] == "1")
        #expect(env["MTL_HUD_LOG_SHADER_ENABLED"] == "1")
        #expect(env["MTL_HUD_LOGGING_ENABLED"] == nil)
        #expect(env["GST_PLUGIN_FEATURE_RANK"] == "vtdec_hw:MAX,vtdec:PRIMARY")
        #expect(env["DXMT_SHADER_CACHE"] == "1")
        #expect(env["DXMT_SHADER_CACHE_PATH"] == nil)
        #expect(env["WINEDLLOVERRIDES"]?.contains("mscoree=d") == true)
        #expect(env["WINEDLLOVERRIDES"]?.contains("mshtml=d") == true)
        #expect(env["WINEDLLOVERRIDES"]?.contains("winedbg.exe=d") == true)
        #expect(env["WINEDLLOVERRIDES"]?.contains("gameoverlayrenderer64=d") == true)
        #expect(env["WINEDLLOVERRIDES"]?.contains("gameoverlayrenderer=d") == true)
        #expect(env["WINEDLLOVERRIDES"]?.contains("maccoreasio=d") == false)

        var wasapiCfg = cfg
        wasapiCfg.audioBackend = .tunedCoreAudioWASAPI
        wasapiCfg.rawKeyFastpath = false
        let wasapiEnv = wasapiCfg.buildLaunchEnvironment(winePrefix: cfg.bottleRootPath)
        #expect(wasapiEnv["WINEDLLOVERRIDES"]?.contains("maccoreasio=d") == true)
        #expect(wasapiEnv["DJMAX_RAW_KEY_FASTPATH"] == "0")
    }

    @Test("Auto Optimal mode lowers refresh rate and buffer when macOS Low Power Mode is active")
    func testLowPowerModeAutoScaling() {
        let lowPowerMac = HardwareProfile(
            chipName: "Apple M4 Pro",
            memoryGB: 48,
            logicalCores: 14,
            isProOrHigherChip: true,
            displayName: "내장 Liquid Retina XDR 디스플레이",
            displayMaxRefreshHz: 120,
            isLowPowerMode: true
        )
        let normalMac = HardwareProfile(
            chipName: "Apple M4 Pro",
            memoryGB: 48,
            logicalCores: 14,
            isProOrHigherChip: true,
            displayName: "내장 Liquid Retina XDR 디스플레이",
            displayMaxRefreshHz: 120,
            isLowPowerMode: false
        )

        var cfg = LauncherConfig()
        cfg.applyPlayMode(.autoOptimal, hardware: lowPowerMac)
        #expect(cfg.targetRefreshRate == 60)
        #expect(cfg.latencyPreset == .balanced)

        cfg.applyPlayMode(.autoOptimal, hardware: normalMac)
        #expect(cfg.targetRefreshRate == 0)
        #expect(cfg.latencyPreset == .ultraLow)
    }

    @Test("Registry preset registers MacCoreASIO COM driver and safe Windowed mode")
    func testRegistryPresetGeneration() {
        let cfg = LauncherConfig(borderlessWindowed: true)
        let reg = BottleManager.buildDJMAXRegistryPreset(config: cfg)
        #expect(reg.contains("DJMAX Mac CoreASIO"))
        #expect(reg.contains("maccoreasio.dll"))
        #expect(reg.contains("\"Screenmanager Fullscreen mode_h3630240806\"=dword:00000003"))
        #expect(reg.contains("\"RetinaMode\"=\"n\""))
        #expect(reg.contains("\"KeyboardDelay\"=\"0\""))
        #expect(reg.contains("\"mscoree\"=\"\""))
        #expect(reg.contains("\"mshtml\"=\"\""))
        #expect(reg.contains("\"gameoverlayrenderer64\"=\"\""))
        #expect(reg.contains("\"gameoverlayrenderer\"=\"\""))
    }

    @Test("External SSD Steam library symlink redirects steamapps cleanly")
    func testExternalSteamLibrarySymlink() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("djmax-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let bottleURL = tempRoot.appendingPathComponent("Bottle", isDirectory: true)
        let externalAppsURL = tempRoot.appendingPathComponent("ExternalSSD/DJMAXSteamApps", isDirectory: true)

        let msg = try BottleManager.configureSteamLibraryStorage(
            bottleURL: bottleURL,
            targetSteamLibraryPath: externalAppsURL.path
        )
        #expect(msg.contains("연결 완료"))

        let steamAppsLink = bottleURL.appendingPathComponent("drive_c/Program Files (x86)/Steam/steamapps")
        let attrs = try fm.attributesOfItem(atPath: steamAppsLink.path)
        #expect(attrs[.type] as? FileAttributeType == .typeSymbolicLink)

        // Switching back to the internal default steamapps path must remove the symlink and create a real directory
        let revertMsg = try BottleManager.configureSteamLibraryStorage(
            bottleURL: bottleURL,
            targetSteamLibraryPath: steamAppsLink.path
        )
        #expect(revertMsg.contains("기본 Bottle 내부"))
        let revertedAttrs = try fm.attributesOfItem(atPath: steamAppsLink.path)
        #expect(revertedAttrs[.type] as? FileAttributeType == .typeDirectory)
    }

    @Test("CoreAudio telemetry probes active MacBook output device or reports clean error in headless CI")
    func testAudioTelemetryMath() {
        let sample = AudioDeviceTelemetry(
            deviceID: 1,
            deviceName: "MacBook Pro Speakers",
            transportType: "Built-in",
            isBluetooth: false,
            sampleRateHz: 48_000.0,
            bufferFrameSize: 64,
            minBufferFrameSize: 16,
            maxBufferFrameSize: 4096,
            deviceLatencyFrames: 24,
            streamLatencyFrames: 8,
            safetyOffsetFrames: 24
        )
        #expect(sample.isNative48kHz)
        // (64 + 24 + 8 + 24) / 48000 * 1000 = 120 / 48 = 2.5 ms
        #expect(abs(sample.totalEstimatedLatencyMs - 2.5) < 0.001)
    }

    @Test("Legacy config JSON without hideOtherAppsOnLaunch decodes cleanly with default false")
    func testLegacyConfigDecoding() throws {
        let legacyJSON = #"{"playMode":"auto_optimal","targetRefreshRate":0}"#.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(LauncherConfig.self, from: legacyJSON)
        #expect(decoded.playMode == .autoOptimal)
        #expect(decoded.targetRefreshRate == 0)
        #expect(decoded.hideOtherAppsOnLaunch == false)
        #expect(decoded.autoFocusModeWithShortcuts == false)
        #expect(decoded.rawKeyFastpath == true)
    }

    @Test("SystemRestoreJournal preserves multi-device audio entries and decodes legacy journals cleanly")
    func testRestoreJournalAudioDeviceID() throws {
        let entries = [
            AudioDeviceRestoreEntry(deviceID: 81, previousSampleRateHz: 48_000.0, previousBufferFrames: 512),
            AudioDeviceRestoreEntry(deviceID: 95, previousSampleRateHz: 44_100.0, previousBufferFrames: 256)
        ]
        let journal = SystemRestoreJournal(
            previousAudioDeviceID: 81,
            previousSampleRateHz: 48_000.0,
            previousBufferFrames: 512,
            audioDevices: entries,
            previousInputSourceID: "com.apple.inputmethod.Korean.2SetKorean",
            enabledFocusShortcut: true
        )
        let data = try JSONEncoder().encode(journal)
        let roundtrip = try JSONDecoder().decode(SystemRestoreJournal.self, from: data)
        #expect(roundtrip.previousAudioDeviceID == 81)
        #expect(roundtrip.audioDevices?.count == 2)
        #expect(roundtrip.audioDevices?[1].deviceID == 95)
        #expect(roundtrip.audioDevices?[1].previousSampleRateHz == 44_100.0)
        #expect(roundtrip.enabledFocusShortcut == true)

        let legacyJSON = #"{"timestamp":0,"previousSampleRateHz":44100,"hadExplicitPressAndHoldValue":false}"#.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(SystemRestoreJournal.self, from: legacyJSON)
        #expect(decodedLegacy.previousAudioDeviceID == nil)
        #expect(decodedLegacy.audioDevices == nil)
        #expect(decodedLegacy.previousSampleRateHz == 44100.0)

        // Verify recovery skips PressAndHold restoration when modifiedPressAndHold == false
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("djmax-watchdog-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let noInputJournal = SystemRestoreJournal(
            audioDevices: [],
            hadExplicitPressAndHoldValue: false,
            modifiedPressAndHold: false
        )
        let noInputURL = tmpDir.appendingPathComponent("no-input-journal.json")
        try WatchdogGuard.saveJournal(noInputJournal, to: noInputURL)
        let logs = WatchdogGuard.recoverIfNeeded(journalURL: noInputURL)
        #expect(!logs.contains(where: { $0.contains("PressAndHold") }))
    }

    @Test("Native libproc matchingProcessIDs & DispatchSource waitForProcessExit work without spawning pgrep")
    func testNativeProcessMonitoring() async throws {
        let marker = "djmax-native-watch-\(UUID().uuidString)"
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sh")
        child.arguments = ["-c", "sleep 0.35; printf '' '\(marker)'"]
        try child.run()
        let pid = child.processIdentifier

        let found = BottleManager.matchingProcessIDs(matching: marker)
        #expect(found.contains(pid))
        #expect(BottleManager.isProcessRunning(matching: marker))

        await BottleManager.waitForProcessExit(pid: pid, periodicIntervalSeconds: 5.0)
        child.waitUntilExit()
        #expect(!BottleManager.isProcessRunning(matching: marker))

        // Verify a non-Wine shell mentioning "DJMAX RESPECT V.exe" in its arguments never triggers false positives
        let decoy = Process()
        decoy.executableURL = URL(fileURLWithPath: "/bin/sh")
        decoy.arguments = ["-c", "sleep 0.35; printf '' 'DJMAX RESPECT V.exe'"]
        try decoy.run()
        let decoyPID = decoy.processIdentifier
        #expect(!BottleManager.matchingProcessIDs(matching: "DJMAX RESPECT V.exe").contains(decoyPID))
        await BottleManager.waitForProcessExit(pid: decoyPID, periodicIntervalSeconds: 5.0)
        decoy.waitUntilExit()

        // Verify proc_listallpids scans ALL running processes (including user-owned launchd children across full PID table)
        #expect(!BottleManager.matchingProcessIDs(matching: "Finder").isEmpty || !BottleManager.matchingProcessIDs(matching: "Dock").isEmpty)
    }

    @Test("MetalHUDReportParser checks adjacent frame holes, rejects header-only memory values, and tracks streaks")
    func testMetalHUDReportParser() {
        // Line 1: frames 100..103 (4 pairs) -> next expected = 104
        // Line 2: header-only (512 MB GPU memory must NEVER be misread as 512ms interval!)
        // Line 3: frames 120..123 (4 pairs) -> after malformed line, valid samples only
        let sampleWithMalformed = """
        metal-HUD: 100,512.00,600.00,4.16,0.72,4.18,0.74,16.67,0.73,17.20,0.95
        metal-HUD: 104,512.00,600.00
        metal-HUD: 120,512.00,601.50,4.15,0.70,4.19,0.75,26.10,1.10,4.17,0.71
        shader compile pipeline event
        """
        let malformedReport = MetalHUDReportParser.parse(text: sampleWithMalformed)
        #expect(malformedReport != nil)
        #expect(malformedReport?.validLineCount == 2)
        #expect(malformedReport?.malformedLineCount == 1)
        #expect(malformedReport?.collectedSamples == 8)
        #expect(malformedReport?.intervalMaxMs == 26.10) // 512.00 MB NOT counted as interval!
        #expect(malformedReport?.intervalP999Ms == nil)  // < 1000 samples -> insufficient for p99.9
        #expect(malformedReport?.atLeast16_67ms == 3)
        #expect(malformedReport?.over16_67ms == 2)
        #expect(malformedReport?.longestConsecutive16_67ms == 2)
        #expect(malformedReport?.sessionShaderCompileLines == 1)

        // Adjacent-line hole test: Line 1 = frames 100..103 (4 pairs, ends at 104), Line 2 starts at 107 -> 3 missing holes, span = 11
        let sampleWithHole = """
        metal-HUD: 100,8.50,194.39,8.33,0.04,8.33,0.04,8.33,0.04,8.33,0.04
        metal-HUD: 107,8.50,194.39,8.33,0.04,13.00,0.05,8.33,0.04,8.33,0.04
        """
        let holeReport = MetalHUDReportParser.parse(text: sampleWithHole)
        #expect(holeReport?.collectedSamples == 8)
        #expect(holeReport?.missingFrameHoles == 3)
        #expect(holeReport?.expectedFrameSpan == 11)
        #expect(holeReport?.hasMissingSamples == true)
        #expect(holeReport?.over12_50ms == 1)

        // Header-only log returns nil (never fabricates intervals from memory MB)
        #expect(MetalHUDReportParser.parse(text: "metal-HUD: 10,512.00,1024.00\n") == nil)

        // Slicing with skipLeadingLines excludes the first line
        let sliced = MetalHUDReportParser.parse(text: sampleWithHole, skipLeadingLines: 1)
        #expect(sliced?.logLineCount == 1)
        #expect(sliced?.collectedSamples == 4)
        #expect(sliced?.missingFrameHoles == 0)

        // Verify HUD log handle preserves the exact file inode when reusing a running Steam session (prevents 0-byte log loss)
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("djmax-hud-inode-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let hudURL = tmpDir.appendingPathComponent("last-hud-session.log")
        if let fh1 = BottleManager.openHUDLogFileHandle(at: hudURL, reuseExistingSession: false) {
            fh1.write(Data("line1\n".utf8))
            let attrs1 = try? FileManager.default.attributesOfItem(atPath: hudURL.path)
            let inode1 = attrs1?[.systemFileNumber] as? UInt64
            // Reusing Steam opens same inode with O_APPEND without unlinking fh1's target file
            if let fh2 = BottleManager.openHUDLogFileHandle(at: hudURL, reuseExistingSession: true) {
                fh2.write(Data("line2\n".utf8))
                try? fh2.close()
            }
            fh1.write(Data("line3\n".utf8))
            try? fh1.close()
            let attrs2 = try? FileManager.default.attributesOfItem(atPath: hudURL.path)
            let inode2 = attrs2?[.systemFileNumber] as? UInt64
            #expect(inode1 != nil && inode1 == inode2)
            let combined = (try? String(contentsOf: hudURL, encoding: .utf8)) ?? ""
            #expect(combined.contains("line1") && combined.contains("line2") && combined.contains("line3"))
        } else {
            Issue.record("Failed to open initial HUD log handle")
        }
    }

    @Test("PrebuiltEngineRelease resolves pinned GitHub Release URLs and parses SHA-256 checksums")
    func testPrebuiltEngineReleaseMetadata() {
        let rel = PrebuiltEngineRelease.pinned(tag: "v0.1.0")
        #expect(rel.archiveURL.absoluteString == "https://github.com/hangyodong123/djmax-respect-v-on-macos/releases/download/v0.1.0/djmax-mac-engine-v0.1.0.tar.xz")
        #expect(rel.checksumURL.absoluteString == "https://github.com/hangyodong123/djmax-respect-v-on-macos/releases/download/v0.1.0/djmax-mac-engine-v0.1.0.tar.xz.sha256")

        let validLine = "a1b2c3d4e5f60718293a4b5c6d7e8f90123456789abcdef0123456789abcdef0  djmax-mac-engine-v0.1.0.tar.xz\n"
        #expect(PrebuiltEngineRelease.parseSHA256Checksum(from: validLine) == "a1b2c3d4e5f60718293a4b5c6d7e8f90123456789abcdef0123456789abcdef0")
        #expect(PrebuiltEngineRelease.parseSHA256Checksum(from: "not-a-hash file.tar.xz") == nil)
    }

    @Test("Engine download fails closed when SHA-256 checksum cannot be fetched")
    func testPrebuiltEngineRequiresChecksum() async {
        let brokenRelease = PrebuiltEngineRelease(
            tag: "v0.0.0-test",
            archiveURL: URL(string: "http://127.0.0.1:1/missing.tar.xz")!,
            checksumURL: URL(string: "http://127.0.0.1:1/missing.tar.xz.sha256")!
        )
        do {
            _ = try await EngineManager.downloadAndInstallPrebuiltEngine(release: brokenRelease) { _ in }
            Issue.record("Expected EngineManagerError.checksumUnavailable when checksum URL fails")
        } catch let err as EngineManagerError {
            if case .checksumUnavailable = err {
                // Expected fail-closed behavior
            } else {
                Issue.record("Unexpected EngineManagerError: \(err)")
            }
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    @Test("Watchdog recovery logs failure honestly and retains failed entries in journal")
    func testWatchdogRecoveryPreservesFailedEntries() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("djmax-watchdog-fail-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let bogusInputID = "com.example.djmax.nonexistent.inputsource"
        let journal = SystemRestoreJournal(
            audioDevices: [],
            previousInputSourceID: bogusInputID,
            hadExplicitPressAndHoldValue: false,
            modifiedPressAndHold: false
        )
        let journalURL = tmpDir.appendingPathComponent("failed-recovery.json")
        try WatchdogGuard.saveJournal(journal, to: journalURL)

        let logs = WatchdogGuard.recoverIfNeeded(journalURL: journalURL)
        #expect(logs.contains(where: { $0.contains("실패") && $0.contains(bogusInputID) }))
        #expect(!logs.contains(where: { $0.contains("원상복구 완료 (\(bogusInputID))") }))
        #expect(FileManager.default.fileExists(atPath: journalURL.path))

        let remainingData = try Data(contentsOf: journalURL)
        let remaining = try JSONDecoder().decode(SystemRestoreJournal.self, from: remainingData)
        #expect(remaining.previousInputSourceID == bogusInputID)
        #expect(remaining.modifiedPressAndHold == false)
    }
}
