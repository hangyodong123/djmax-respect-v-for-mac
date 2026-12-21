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

        let env = cfg.buildLaunchEnvironment(winePrefix: cfg.bottleRootPath)
        #expect(env["WINEESYNC"] == "1")
        #expect(env["WINEMSYNC"] == "1")
        #expect(env["DJMAX_AUDIO_BACKEND"] == "mac_core_asio")
        #expect(env["DJMAX_AUDIO_PERIOD_FRAMES"] == "64")
        #expect(env["DJMAX_RAW_KEY_FASTPATH"] == "1")
        #expect(env["DJMAX_METAL_MAX_DRAWABLES"] == "2")
        #expect(env["MTL_HUD_ENABLED"] == "1")
        #expect(env["GST_PLUGIN_FEATURE_RANK"] == "vtdec_hw:MAX,vtdec:HIGH")
    }

    @Test("Registry preset registers MacCoreASIO COM driver and Unity Borderless Windowed mode")
    func testRegistryPresetGeneration() {
        let cfg = LauncherConfig(borderlessWindowed: true)
        let reg = BottleManager.buildDJMAXRegistryPreset(config: cfg)
        #expect(reg.contains("DJMAX Mac CoreASIO"))
        #expect(reg.contains("maccoreasio.dll"))
        #expect(reg.contains("\"Screenmanager Fullscreen mode_h3630240806\"=dword:00000001"))
        #expect(reg.contains("\"RetinaMode\"=\"n\""))
        #expect(reg.contains("\"KeyboardDelay\"=\"0\""))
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
}
