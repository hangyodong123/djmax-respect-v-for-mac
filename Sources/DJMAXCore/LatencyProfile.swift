import Foundation

/// Audio output backend strategy (incorporating the Arca.live ASIO low-latency guide natively on macOS).
public enum AudioBackendMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case macCoreASIO = "mac_core_asio"
    case tunedCoreAudioWASAPI = "tuned_wasapi"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .macCoreASIO:
            return "MacCoreASIO 직결 모드 (인게임 F10 -> SOUND -> ASIO 대응)"
        case .tunedCoreAudioWASAPI:
            return "CoreAudio 48kHz 저버퍼 WASAPI 모드 (기본 호환)"
        }
    }
}

/// Rhythm-game latency presets tailored specifically for DJMAX RESPECT V on Apple Silicon.
public enum LatencyPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case extreme32 = "extreme_32"
    case ultraLow = "ultra_low"
    case balanced = "balanced"
    case compatible = "compatible"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .extreme32:
            return "ASIO 극한 (32 Samples / 0.67ms 버퍼)"
        case .ultraLow:
            return "초저지연 (64 Samples / 1.33ms 버퍼 · ASIO 권장)"
        case .balanced:
            return "균형 (128 Samples / 2.67ms 버퍼)"
        case .compatible:
            return "안정 (256 Samples / 5.33ms 버퍼)"
        }
    }

    public var subtitle: String {
        switch self {
        case .extreme32:
            return "M4 Pro/Max 유선 오디오 전용 극한 판정 세팅 (사운드 크랙 발생 시 64로 조정)"
        case .ultraLow:
            return "ASIO 가이드 표준 64샘플 세팅. M1~M4 맥북 내장 스피커/유선 이어폰 최적"
        case .balanced:
            return "백그라운드 앱(디스코드 등) 병행 시에도 노이즈 없는 안정적 저지연"
        case .compatible:
            return "저전력 모드 또는 외장 USB 허브 연결 환경용"
        }
    }

    /// Target audio period frames at 48,000 Hz (used by CoreAudio host, MacCoreASIO, & patched winecoreaudio.drv).
    public var audioPeriodFrames: UInt32 {
        switch self {
        case .extreme32: return 32
        case .ultraLow: return 64
        case .balanced: return 128
        case .compatible: return 256
        }
    }

    /// Target swapchain drawable queue depth (used by custom patched DXMT).
    public var maxDrawableCount: Int {
        switch self {
        case .extreme32, .ultraLow, .balanced: return 2
        case .compatible: return 3
        }
    }
}

/// Engine flavor allowing instant A/B comparison between stock Wine+DXMT and DJMAX custom-patched builds.
public enum EngineTrack: String, CaseIterable, Codable, Sendable, Identifiable {
    case stockBaseline = "stock_baseline"
    case djmaxPatched = "djmax_patched"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .stockBaseline:
            return "Baseline (순정 Wine + DXMT · 비교 기준점)"
        case .djmaxPatched:
            return "DJMAX Custom Low-Latency (커스텀 패치 엔진)"
        }
    }
}

/// Complete user configuration persisted at ~/Library/Application Support/DJMAXMac/config.json.
public struct LauncherConfig: Codable, Sendable, Equatable {
    public var bottleRootPath: String
    public var steamLibraryPath: String
    public var audioBackend: AudioBackendMode
    public var latencyPreset: LatencyPreset
    public var engineTrack: EngineTrack
    public var targetRefreshRate: Int
    public var forceSDR: Bool
    public var lockSampleRate48k: Bool
    public var lockASCIIInputSource: Bool
    public var showMetalHUD: Bool
    public var borderlessWindowed: Bool
    public var hardwareBGADecoding: Bool
    public var lightweightSteamMode: Bool

    public init(
        bottleRootPath: String = LauncherPaths.defaultBottleURL.path,
        steamLibraryPath: String = LauncherPaths.defaultSteamLibraryURL.path,
        audioBackend: AudioBackendMode = .macCoreASIO,
        latencyPreset: LatencyPreset = .ultraLow,
        engineTrack: EngineTrack = .stockBaseline,
        targetRefreshRate: Int = 120,
        forceSDR: Bool = true,
        lockSampleRate48k: Bool = true,
        lockASCIIInputSource: Bool = true,
        showMetalHUD: Bool = false,
        borderlessWindowed: Bool = true,
        hardwareBGADecoding: Bool = true,
        lightweightSteamMode: Bool = true
    ) {
        self.bottleRootPath = bottleRootPath
        self.steamLibraryPath = steamLibraryPath
        self.audioBackend = audioBackend
        self.latencyPreset = latencyPreset
        self.engineTrack = engineTrack
        self.targetRefreshRate = targetRefreshRate
        self.forceSDR = forceSDR
        self.lockSampleRate48k = lockSampleRate48k
        self.lockASCIIInputSource = lockASCIIInputSource
        self.showMetalHUD = showMetalHUD
        self.borderlessWindowed = borderlessWindowed
        self.hardwareBGADecoding = hardwareBGADecoding
        self.lightweightSteamMode = lightweightSteamMode
    }

    /// Generates the real `DXMT_CONFIG` string understood by 3Shain/dxmt (plus custom patched keys).
    public func buildDXMTConfigString() -> String {
        var pairs: [String] = []
        if forceSDR {
            // Prevents XDR/HDR compositing lag & white-screen switches on MacBook Pro displays
            pairs.append("dxgi.forceSDR=True")
        }
        if targetRefreshRate > 0 {
            pairs.append("d3d11.preferredMaxFrameRate=\(targetRefreshRate)")
        }
        return pairs.joined(separator: ";")
    }

    /// Generates all environment variables applied when launching Steam / DJMAX RESPECT V.
    public func buildLaunchEnvironment(winePrefix: String) -> [String: String] {
        var env: [String: String] = [
            "WINEPREFIX": winePrefix,
            "WINEDEBUG": "-all",
            "WINEESYNC": "1",
            "WINEMSYNC": "1",
            "DXMT_CONFIG": buildDXMTConfigString(),
            // Custom patched winecoreaudio.drv / MacCoreASIO / winemac.drv / DXMT hooks
            "DJMAX_AUDIO_BACKEND": audioBackend.rawValue,
            "DJMAX_AUDIO_PERIOD_FRAMES": String(latencyPreset.audioPeriodFrames),
            "DJMAX_RAW_KEY_FASTPATH": "1",
            "DJMAX_METAL_MAX_DRAWABLES": String(latencyPreset.maxDrawableCount),
            // Force DLL overrides so DXMT d3d11/dxgi and GStreamer media foundation run cleanly
            "WINEDLLOVERRIDES": "d3d11,dxgi=n,b;winemenubuilder.exe=d;mscoree=d"
        ]
        if showMetalHUD {
            env["MTL_HUD_ENABLED"] = "1"
        }
        if hardwareBGADecoding {
            // Offloads DJMAX BGA video decoding to Apple Silicon's <1W dedicated VideoToolbox media engine
            env["GST_PLUGIN_FEATURE_RANK"] = "vtdec_hw:MAX,vtdec:HIGH"
        }
        return env
    }
}

public enum LauncherPaths {
    public static var appSupportURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("DJMAXMac", isDirectory: true)
    }

    public static var enginesRootURL: URL {
        appSupportURL.appendingPathComponent("Engines", isDirectory: true)
    }

    public static var stockWineRootURL: URL {
        enginesRootURL.appendingPathComponent("wine-baseline", isDirectory: true)
    }

    public static var patchedWineRootURL: URL {
        enginesRootURL.appendingPathComponent("wine-djmax-patched", isDirectory: true)
    }

    public static var stockDXMTRootURL: URL {
        enginesRootURL.appendingPathComponent("dxmt-baseline", isDirectory: true)
    }

    public static var patchedDXMTRootURL: URL {
        enginesRootURL.appendingPathComponent("dxmt-djmax-patched", isDirectory: true)
    }

    public static var defaultBottleURL: URL {
        appSupportURL.appendingPathComponent("Bottles/DJMAX", isDirectory: true)
    }

    public static var defaultSteamLibraryURL: URL {
        defaultBottleURL.appendingPathComponent("drive_c/Program Files (x86)/Steam/steamapps", isDirectory: true)
    }

    public static var configFileURL: URL {
        appSupportURL.appendingPathComponent("config.json", isDirectory: false)
    }

    public static var restoreJournalURL: URL {
        appSupportURL.appendingPathComponent("restore-journal.json", isDirectory: false)
    }

    public static func loadConfig() -> LauncherConfig {
        guard let data = try? Data(contentsOf: configFileURL),
              let decoded = try? JSONDecoder().decode(LauncherConfig.self, from: data) else {
            return LauncherConfig()
        }
        return decoded
    }

    public static func saveConfig(_ config: LauncherConfig) throws {
        try FileManager.default.createDirectory(at: appSupportURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: configFileURL, options: .atomic)
    }
}
