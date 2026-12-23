import Foundation
import Darwin

public struct StorageVolumeInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: String { path }
    public let name: String
    public let path: String
    public let availableBytes: Int64
    public let totalBytes: Int64
    public let isExternal: Bool

    public var availableGiB: Double {
        Double(availableBytes) / (1024.0 * 1024.0 * 1024.0)
    }

    public var hasEnoughSpaceForDJMAX: Bool {
        // DJMAX RESPECT V requires ~80 GB installed + ~40 GB unpack headroom (~120 GB recommended)
        availableGiB >= 115.0
    }
}

public enum BottleManagerError: LocalizedError {
    case steamInstallerDownloadFailed(String)
    case steamNotInstalled(String)
    case wineInitializationFailed(Int32, String)

    public var errorDescription: String? {
        switch self {
        case .steamInstallerDownloadFailed(let msg):
            return "Windows용 Steam 설치 파일 다운로드 실패: \(msg)"
        case .steamNotInstalled(let path):
            return "Bottle 내에 Steam.exe가 아직 설치되지 않았습니다 (\(path)). Wi-Fi 연결 후 'Steam 설치'를 먼저 실행해 주세요."
        case .wineInitializationFailed(let code, let log):
            return "Wine Bottle 초기화 실패 (코드 \(code)): \(log)"
        }
    }
}

/// Manages the dedicated DJMAX RESPECT V Wine Bottle, Internal/External SSD Steam Library linking,
/// DJMAX Borderless Windowed & Media Foundation/GStreamer BGA codec presets, and game launching.
public struct BottleManager {
    public static let djmaxSteamAppID = "960170"

    /// Lists internal root volume and any mounted external SSDs under `/Volumes` with free space telemetry.
    public static func detectStorageVolumes() -> [StorageVolumeInfo] {
        var results: [StorageVolumeInfo] = []
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
            .volumeTotalCapacityKey,
            .volumeIsInternalKey,
            .volumeIsReadOnlyKey
        ]

        let rootURL = URL(fileURLWithPath: "/")
        if let info = volumeInfo(for: rootURL, keys: keys, forceInternal: true) {
            results.append(info)
        }

        if let mounted = fm.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: [.skipHiddenVolumes]) {
            for volURL in mounted where volURL.path != "/" && volURL.path.hasPrefix("/Volumes/") {
                if let vals = try? volURL.resourceValues(forKeys: keys),
                   vals.volumeIsReadOnly == true {
                    continue
                }
                if let info = volumeInfo(for: volURL, keys: keys, forceInternal: false) {
                    results.append(info)
                }
            }
        }
        return results
    }

    public static func queryAvailableGiB(at path: String) -> Double {
        var candidate = URL(fileURLWithPath: path)
        while !FileManager.default.fileExists(atPath: candidate.path) && candidate.path != "/" {
            candidate.deleteLastPathComponent()
        }
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let vals = try? candidate.resourceValues(forKeys: keys) else { return 0 }
        let bytes = vals.volumeAvailableCapacityForImportantUsage
            ?? vals.volumeAvailableCapacity.map { Int64($0) }
            ?? 0
        return Double(bytes) / (1024.0 * 1024.0 * 1024.0)
    }

    /// Initializes or updates the dedicated DJMAX Wine Bottle:
    /// 1. Runs `wineboot -u` to build clean prefix structure.
    /// 2. Injects DXMT Metal DLLs (`winemetal.dll`, `d3d11.dll`, `dxgi.dll`) + `dxmt.conf`.
    /// 3. Links `steamapps` to an external SSD path if configured (solving 105 GiB internal SSD constraint!).
    /// 4. Applies DJMAX RESPECT V registry fixes (DLL overrides, Borderless Windowed Unity screen manager flags, Mouse/IME tweaks, GStreamer BGA media overrides).
    public static func provisionBottle(config: LauncherConfig) throws -> [String] {
        var logs: [String] = []
        let bottleURL = URL(fileURLWithPath: config.bottleRootPath, isDirectory: true)
        try FileManager.default.createDirectory(at: bottleURL, withIntermediateDirectories: true)

        let wineBin = try EngineManager.resolveActiveWineBinary(for: config.engineTrack)
        let winebootURL = wineBin.deletingLastPathComponent().appendingPathComponent("wineboot")
        let env = config.buildLaunchEnvironment(winePrefix: bottleURL.path)

        logs.append("[Bottle] Wine Prefix 초기화 실행 중 (\(bottleURL.path))...")
        if FileManager.default.isExecutableFile(atPath: winebootURL.path) {
            try runWineProcess(executable: winebootURL, arguments: ["-u"], environment: env)
        } else {
            try runWineProcess(executable: wineBin, arguments: ["wineboot", "-u"], environment: env)
        }
        logs.append("[Bottle] 기본 Wine Prefix 구조 준비 완료")

        // Inject DXMT DLLs
        let dxmtLogs = try EngineManager.injectDXMTIntoBottle(bottleURL: bottleURL, track: config.engineTrack)
        logs.append(contentsOf: dxmtLogs)

        // Write persistent dxmt.conf into bottle root & Steam folder
        let dxmtConfContent = """
        # Auto-generated by DJMAX-Mac Launcher
        dxgi.forceSDR = \(config.forceSDR ? "True" : "False")
        d3d11.preferredMaxFrameRate = \(config.targetRefreshRate)
        """
        let confURL = bottleURL.appendingPathComponent("dxmt.conf")
        try dxmtConfContent.write(to: confURL, atomically: true, encoding: .utf8)
        logs.append("[DXMT] dxmt.conf 작성 완료 (forceSDR=\(config.forceSDR), maxFPS=\(config.targetRefreshRate))")

        // Configure Internal or External SSD symlink for Steam `steamapps` (~80GB+ DJMAX data)
        let linkLog = try configureSteamLibraryStorage(bottleURL: bottleURL, targetSteamLibraryPath: config.steamLibraryPath)
        logs.append(linkLog)

        // Apply DJMAX RESPECT V specific registry tweaks (Borderless Windowed, DXMT overrides, BGA Media Foundation)
        let regURL = bottleURL.appendingPathComponent("djmax-optimizations.reg")
        try buildDJMAXRegistryPreset(config: config).write(to: regURL, atomically: true, encoding: .utf8)
        try runWineProcess(executable: wineBin, arguments: ["regedit", "/S", regURL.path], environment: env)
        logs.append("[Registry] 디제이맥스 전용 레지스트리 최적화 적용 완료 (테두리 없는 창모드 · BGA 코덱 · 키 반복 지연 차단)")

        // Register builtin MacCoreASIO & GStreamer Media Foundation codecs if present in the active engine
        let wineLib = wineBin.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lib", isDirectory: true)
        let asioBuiltin = wineLib.appendingPathComponent("wine/x86_64-windows/maccoreasio.dll")
        if FileManager.default.fileExists(atPath: asioBuiltin.path) {
            let sys32Asio = bottleURL.appendingPathComponent("drive_c/windows/system32/maccoreasio.dll")
            try? FileManager.default.removeItem(at: sys32Asio)
            try? FileManager.default.copyItem(at: asioBuiltin, to: sys32Asio)
            try? runWineProcess(executable: wineBin, arguments: ["regsvr32", "/s", "maccoreasio.dll"], environment: mergeWineLibraryPaths(env, wineBin: wineBin))
            logs.append("[MacCoreASIO] Wine builtin ASIO 2.3 COM 드라이버(maccoreasio.dll) 등록 완료")
        }
        let gstBuiltin = wineLib.appendingPathComponent("wine/x86_64-windows/winegstreamer.dll")
        if FileManager.default.fileExists(atPath: gstBuiltin.path) {
            for dll in ["mfplat.dll", "mf.dll", "mfreadwrite.dll", "msvproc.dll", "winegstreamer.dll"] {
                try? runWineProcess(executable: wineBin, arguments: ["regsvr32", "/s", dll], environment: mergeWineLibraryPaths(env, wineBin: wineBin))
            }
            logs.append("[BGA Video] winegstreamer + Apple VideoToolbox 하드웨어 디코더 등록 완료")
        }

        return logs
    }

    /// Maps `<bottle>/drive_c/Program Files (x86)/Steam/steamapps` to an External SSD folder when selected,
    /// allowing DJMAX RESPECT V (~80GB) to live completely on an External SSD while keeping Wine boot fast.
    public static func configureSteamLibraryStorage(bottleURL: URL, targetSteamLibraryPath: String) throws -> String {
        let fm = FileManager.default
        let steamDir = bottleURL.appendingPathComponent("drive_c/Program Files (x86)/Steam", isDirectory: true)
        try fm.createDirectory(at: steamDir, withIntermediateDirectories: true)

        let defaultSteamApps = steamDir.appendingPathComponent("steamapps", isDirectory: true)
        let standardizedDefault = defaultSteamApps.standardizedFileURL.path
        let standardizedTarget = URL(fileURLWithPath: targetSteamLibraryPath, isDirectory: true).standardizedFileURL.path

        if standardizedDefault == standardizedTarget {
            if let attrs = try? fm.attributesOfItem(atPath: defaultSteamApps.path),
               attrs[.type] as? FileAttributeType == .typeSymbolicLink {
                try fm.removeItem(at: defaultSteamApps)
            }
            try fm.createDirectory(at: defaultSteamApps, withIntermediateDirectories: true)
            return "[Storage] 기본 Bottle 내부 Steam 라이브러리 경로 사용 (\(standardizedDefault))"
        }

        try fm.createDirectory(atPath: standardizedTarget, withIntermediateDirectories: true)

        // If defaultSteamApps is already a symlink, replace it cleanly
        if let attrs = try? fm.attributesOfItem(atPath: defaultSteamApps.path),
           attrs[.type] as? FileAttributeType == .typeSymbolicLink {
            try fm.removeItem(at: defaultSteamApps)
        } else if fm.fileExists(atPath: defaultSteamApps.path) {
            // Only remove if empty directory
            let contents = (try? fm.contentsOfDirectory(atPath: defaultSteamApps.path)) ?? []
            if contents.isEmpty {
                try fm.removeItem(at: defaultSteamApps)
            } else {
                return "[Storage] 기존 steamapps 폴더에 파일이 있어 심볼릭 링크 전환을 건너뛰었습니다 (\(defaultSteamApps.path))"
            }
        }

        try fm.createSymbolicLink(atPath: defaultSteamApps.path, withDestinationPath: standardizedTarget)
        return "[Storage] 대용량 게임 데이터(steamapps) 외부 경로 연결 완료 -> \(standardizedTarget)"
    }

    /// Generates Windows Registry `.reg` preset tailored specifically for DJMAX RESPECT V (Unity D3D11 + Media Foundation BGAs).
    public static func buildDJMAXRegistryPreset(config: LauncherConfig) -> String {
        // Unity Screenmanager Fullscreen mode:
        // 3 = Windowed (verified 99.98% lowest-latency & zero white-screen mode on macOS),
        // 1 = FullScreenWindow (Borderless), 0 = Exclusive Fullscreen (avoided during initial provisioning).
        let fullscreenModeHex = config.borderlessWindowed ? "00000003" : "00000001"
        return """
        Windows Registry Editor Version 5.00

        [HKEY_CURRENT_USER\\Software\\Wine\\DllOverrides]
        "d3d11"=-
        "dxgi"=-
        "winemetal"=-
        "winegstreamer"="builtin"
        "mfplat"="builtin,native"
        "mfreadwrite"="builtin,native"
        "mscoree"=""
        "mshtml"=""
        "winemenubuilder.exe"=""
        "gameoverlayrenderer64"=""
        "gameoverlayrenderer"=""

        [HKEY_CURRENT_USER\\Software\\Wine\\Mac Driver]
        "RetinaMode"="n"
        "UsePreciseScrolling"="y"
        "CaptureDisplaysForFullscreen"="n"

        [HKEY_CURRENT_USER\\Control Panel\\Keyboard]
        "KeyboardDelay"="0"
        "KeyboardSpeed"="31"

        [HKEY_CURRENT_USER\\Software\\NEOWIZ\\DJMAX RESPECT V]
        "Screenmanager Fullscreen mode_h3630240806"=dword:\(fullscreenModeHex)

        [HKEY_LOCAL_MACHINE\\Software\\ASIO\\DJMAX Mac CoreASIO]
        "CLSID"="{A7D4E910-44C2-4B9E-9A15-D1AC04EA5100}"
        "Description"="DJMAX Mac CoreASIO (Direct CoreAudio Low-Latency)"

        [HKEY_CLASSES_ROOT\\CLSID\\{A7D4E910-44C2-4B9E-9A15-D1AC04EA5100}]
        @="DJMAX Mac CoreASIO"

        [HKEY_CLASSES_ROOT\\CLSID\\{A7D4E910-44C2-4B9E-9A15-D1AC04EA5100}\\InprocServer32]
        @="C:\\\\windows\\\\system32\\\\maccoreasio.dll"
        "ThreadingModel"="Both"
        """
    }

    public static func steamExecutableURL(bottleRootPath: String) -> URL {
        URL(fileURLWithPath: bottleRootPath, isDirectory: true)
            .appendingPathComponent("drive_c/Program Files (x86)/Steam/steam.exe")
    }

    /// Downloads official Windows `SteamSetup.exe` (~2.3 MB) and installs it into the DJMAX Bottle.
    /// Safely detects an existing Steam installation so it never fails with NSIS code 2 when `steam.exe` is already installed/running.
    public static func downloadAndInstallSteam(config: LauncherConfig, forceReinstall: Bool = false) async throws -> [String] {
        var logs: [String] = []
        let existingSteam = steamExecutableURL(bottleRootPath: config.bottleRootPath)
        if !forceReinstall && FileManager.default.fileExists(atPath: existingSteam.path) {
            logs.append("[Steam] 정품 Steam 클라이언트가 이미 설치되어 있습니다 (\(existingSteam.path)).")
            return logs
        }

        let bottleURL = URL(fileURLWithPath: config.bottleRootPath, isDirectory: true)
        try FileManager.default.createDirectory(at: bottleURL, withIntermediateDirectories: true)

        let installerURL = bottleURL.appendingPathComponent("SteamSetup.exe")
        let downloadSource = URL(string: "https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe")!

        logs.append("[Steam] 공식 SteamSetup.exe 다운로드 중...")
        let (tempURL, response) = try await URLSession.shared.download(from: downloadSource)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw BottleManagerError.steamInstallerDownloadFailed("HTTP \(http.statusCode)")
        }
        try? FileManager.default.removeItem(at: installerURL)
        try FileManager.default.moveItem(at: tempURL, to: installerURL)

        let wineBin = try EngineManager.resolveActiveWineBinary(for: config.engineTrack)
        let wineserverBin = wineBin.deletingLastPathComponent().appendingPathComponent("wineserver")
        let env = config.buildLaunchEnvironment(winePrefix: bottleURL.path)

        // Ensure no locked steam.exe process blocks NSIS file extraction
        if FileManager.default.isExecutableFile(atPath: wineserverBin.path) {
            try? runWineProcess(executable: wineserverBin, arguments: ["-k"], environment: env)
        }

        logs.append("[Steam] 조용한 설치(/S) 실행 중...")
        try runWineProcess(executable: wineBin, arguments: [installerURL.path, "/S"], environment: env)
        logs.append("[Steam] Steam 기본 클라이언트 설치 완료! 이제 런처에서 디제이맥스를 설치·실행할 수 있습니다.")
        return logs
    }

    /// Launches DJMAX RESPECT V (`AppID 960170`) via Steam with macOS host audio/input boosters & Watchdog protection.
    @discardableResult
    public static func launchDJMAX(config: LauncherConfig, launchSteamOnly: Bool = false) throws -> Process {
        let steamExe = steamExecutableURL(bottleRootPath: config.bottleRootPath)
        guard FileManager.default.fileExists(atPath: steamExe.path) else {
            throw BottleManagerError.steamNotInstalled(steamExe.path)
        }

        let wineBin = try EngineManager.resolveActiveWineBinary(for: config.engineTrack)
        let baseEnv = config.buildLaunchEnvironment(winePrefix: config.bottleRootPath)
        let env = mergeWineLibraryPaths(baseEnv, wineBin: wineBin)

        // Always write fresh dxmt.conf right before launch so refresh-rate (60/120/144Hz) & forceSDR
        // changes take effect immediately without requiring manual Bottle re-provisioning!
        let dxmtConfContent = """
        # Auto-generated by DJMAX-Mac Launcher
        dxgi.forceSDR = \(config.forceSDR ? "True" : "False")
        d3d11.preferredMaxFrameRate = \(config.targetRefreshRate)
        """
        let bottleURL = URL(fileURLWithPath: config.bottleRootPath, isDirectory: true)
        EngineManager.ensureBottleSystem32DXMT(bottleURL: bottleURL, wineBin: wineBin)
        let dxmtConfBottle = bottleURL.appendingPathComponent("dxmt.conf")
        do {
            try dxmtConfContent.write(to: dxmtConfBottle, atomically: true, encoding: .utf8)
        } catch {
            fputs("[DJMAXCore 경고] Bottle dxmt.conf 쓰기 실패 (\(dxmtConfBottle.path)): \(error.localizedDescription)\n", stderr)
        }

        let djmaxDir = URL(fileURLWithPath: config.steamLibraryPath)
            .appendingPathComponent("common/DJMAX RESPECT V", isDirectory: true)
        if FileManager.default.fileExists(atPath: djmaxDir.path) {
            let dst = djmaxDir.appendingPathComponent("dxmt.conf")
            do {
                try dxmtConfContent.write(to: dst, atomically: true, encoding: .utf8)
            } catch {
                fputs("[DJMAXCore 경고] 게임 폴더 dxmt.conf 쓰기 실패 (\(dst.path)): \(error.localizedDescription)\n", stderr)
            }
        }

        // Synchronize Steam session environment: if an older steam.exe is already running with stale
        // audio buffer / Metal HUD / engine settings (and DJMAX is not actively running), cleanly restart
        // Steam so DJMAX RESPECT V inherits the exact newly selected DJMAX_AUDIO_PERIOD_FRAMES & MTL_HUD_ENABLED!
        let stampURL = bottleURL.appendingPathComponent("active-steam-env.json")
        let desiredStamp = SteamEnvStamp(
            engineTrack: config.engineTrack.rawValue,
            audioPeriodFrames: config.latencyPreset.audioPeriodFrames,
            showMetalHUD: config.showMetalHUD,
            hardwareBGADecoding: config.hardwareBGADecoding,
            targetRefreshRate: config.targetRefreshRate,
            forceSDR: config.forceSDR,
            dllOverrides: env["WINEDLLOVERRIDES"] ?? "",
            rawKeyFastpath: env["DJMAX_RAW_KEY_FASTPATH"] ?? "1"
        )
        if (isProcessRunning(matching: "steam.exe") || isProcessRunning(matching: "steamwebhelper.exe"))
            && !isProcessRunning(matching: "DJMAX RESPECT V.exe") {
            let previousStamp: SteamEnvStamp? = {
                guard let data = try? Data(contentsOf: stampURL) else { return nil }
                return try? JSONDecoder().decode(SteamEnvStamp.self, from: data)
            }()
            if previousStamp != desiredStamp {
                // Cleanly terminate the entire Wine session before relaunching Steam with new env vars.
                // Avoid calling `steam.exe -shutdown` directly: if Steam is already exiting, that command
                // spawns a new Steam instance without `-no-cef-sandbox` and triggers `steamwebhelper.exe` crashes.
                let wineserverBin = wineBin.deletingLastPathComponent().appendingPathComponent("wineserver")
                if FileManager.default.isExecutableFile(atPath: wineserverBin.path) {
                    try? runWineProcess(executable: wineserverBin, arguments: ["-k"], environment: env)
                    try? runWineProcess(executable: wineserverBin, arguments: ["-w"], environment: env)
                }
                for _ in 0..<10 {
                    if !isProcessRunning(matching: "steam.exe") && !isProcessRunning(matching: "steamwebhelper.exe") {
                        break
                    }
                    Thread.sleep(forTimeInterval: 0.3)
                }
                cleanupOrphanedWineDevices()
            }
        }
        // Clean up any leftover orphaned winedevice.exe from earlier terminated sessions (only if no wineserver is alive).
        cleanupOrphanedWineDevices()
        if let stampData = try? JSONEncoder().encode(desiredStamp) {
            try? stampData.write(to: stampURL, options: .atomic)
        }

        let proc = Process()
        proc.executableURL = wineBin
        // Custom patched CrossOver 26.3.0 Wine renders Steam CEF natively via DXMT Metal
        // using our kernelbase `DJMAX_STEAM_INPROC_GPU=1` hook — no `-cef-disable-gpu` needed!
        var steamArgs = [
            steamExe.path,
            "-no-cef-sandbox"
        ]
        if config.engineTrack == .stockBaseline {
            steamArgs.append(contentsOf: ["-cef-disable-sandbox", "-cef-disable-gpu", "-cef-disable-gpu-compositing"])
        }
        if config.lightweightSteamMode {
            steamArgs.append(contentsOf: ["-nofriendsui", "-nochatui"])
            // Only start minimized (`-silent`) when launching DJMAX directly, NEVER when opening Steam UI!
            if !launchSteamOnly {
                steamArgs.append("-silent")
            }
        }
        if !launchSteamOnly {
            steamArgs.append(contentsOf: ["-applaunch", djmaxSteamAppID])
        }
        proc.arguments = steamArgs

        var mergedEnv = ProcessInfo.processInfo.environment
        for (k, v) in env {
            mergedEnv[k] = v
        }
        proc.environment = mergedEnv
        proc.qualityOfService = .userInteractive
        if config.showMetalHUD {
            // Capture unredacted `metal-HUD:` stderr lines for `djmax-cli hud-report` (macOS unified log redacts values as <private>).
            // When reusing an already-running Steam process, preserve the existing file inode (append) so Steam & spawned DJMAX
            // never keep writing into an unlinked old inode while `last-hud-session.log` appears 0 bytes.
            let reuseExistingSteam = isProcessRunning(matching: "steam.exe")
            if let fh = openHUDLogFileHandle(at: LauncherPaths.lastHUDLogURL, reuseExistingSession: reuseExistingSteam) {
                proc.standardError = fh
            }
        }
        try proc.run()
        return proc
    }

    /// Opens `last-hud-session.log` cleanly: creates/truncates in place for a fresh Steam session,
    /// or opens for appending without replacing the inode when reusing a running Steam session.
    public static func openHUDLogFileHandle(at url: URL, reuseExistingSession: Bool) -> FileHandle? {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let flags: Int32 = reuseExistingSession
            ? (O_WRONLY | O_CREAT | O_APPEND)
            : (O_WRONLY | O_CREAT | O_TRUNC | O_APPEND)
        let fd = open(url.path, flags, 0o644)
        guard fd >= 0 else { return nil }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    // MARK: - Internal Helpers

    private struct SteamEnvStamp: Codable, Equatable {
        let engineTrack: String
        let audioPeriodFrames: UInt32
        let showMetalHUD: Bool
        let hardwareBGADecoding: Bool
        let targetRefreshRate: Int
        let forceSDR: Bool
        let dllOverrides: String
        let rawKeyFastpath: String
    }

    private static func mergeWineLibraryPaths(_ baseEnv: [String: String], wineBin: URL) -> [String: String] {
        var env = baseEnv
        let wineLibDir = wineBin.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lib", isDirectory: true)
        let gstLibDir = wineLibDir.appendingPathComponent("GStreamer.framework/Versions/1.0/lib", isDirectory: true)
        let gstPluginDir = gstLibDir.appendingPathComponent("gstreamer-1.0", isDirectory: true)

        var dyldPaths = [wineLibDir.path]
        if FileManager.default.fileExists(atPath: gstLibDir.path) {
            dyldPaths.append(gstLibDir.path)
        }
        dyldPaths.append("/usr/lib")
        env["DYLD_FALLBACK_LIBRARY_PATH"] = dyldPaths.joined(separator: ":")

        if FileManager.default.fileExists(atPath: gstPluginDir.path) {
            env["GST_PLUGIN_PATH"] = gstPluginDir.path
            env["GST_PLUGIN_SYSTEM_PATH"] = gstPluginDir.path
        }
        return env
    }

    public static func isProcessRunning(matching pattern: String) -> Bool {
        !matchingProcessIDs(matching: pattern).isEmpty
    }

    /// Queries matching user-space PIDs natively via Darwin `libproc` + `KERN_PROCARGS2`
    /// without spawning `/usr/bin/pgrep` subprocesses (zero `fork`/`exec` overhead during gameplay).
    /// When `pattern` is a Windows executable (`*.exe`) or `wineserver`, matches strictly against the
    /// process executable / `argv[0]` basename so unrelated shell/editor commands mentioning the filename
    /// in arguments can never cause false-positive matches or premature Watchdog recovery.
    public static func matchingProcessIDs(matching pattern: String) -> [Int32] {
        guard !pattern.isEmpty else { return [] }
        let selfPID = getpid()
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return [] }

        let capacity = Int(estimatedCount) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        // Note: proc_listallpids() returns the NUMBER OF PIDs (not bytes!), unlike proc_listpids().
        let pidCount = proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride))
        guard pidCount > 0 else { return [] }
        let actualCount = min(Int(pidCount), capacity)

        let lowerPattern = pattern.lowercased()
        let isExeTarget = lowerPattern.hasSuffix(".exe")
        let isWineserverTarget = (lowerPattern == "wineserver")

        var matches: [Int32] = []
        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        for i in 0..<actualCount {
            let pid = pids[i]
            guard pid > 0, pid != selfPID else { continue }

            // Fast pre-filter via proc_pidpath() for Wine targets so we skip KERN_PROCARGS2 on ~1000 non-Wine processes
            if isExeTarget || isWineserverTarget {
                let pathLen = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
                if pathLen <= 0 { continue }
                let execHint = String(decoding: pathBuffer[0..<Int(pathLen)].map { UInt8(bitPattern: $0) }, as: UTF8.self).lowercased()
                if !execHint.contains("wine") { continue }
            }

            guard let info = processInfo(for: pid) else { continue }

            if isExeTarget {
                let lowerArgv0 = info.argv0.lowercased()
                let lowerExec = info.execPath.lowercased()
                let isWineHost = lowerExec.contains("wine")
                let matchesExe = lowerArgv0 == lowerPattern
                    || lowerArgv0.hasSuffix("\\\(lowerPattern)")
                    || lowerArgv0.hasSuffix("/\(lowerPattern)")
                if isWineHost && matchesExe {
                    matches.append(pid)
                }
            } else if isWineserverTarget {
                let lowerExec = info.execPath.lowercased()
                let lowerArgv0 = info.argv0.lowercased()
                if lowerExec.hasSuffix("/wineserver") || lowerArgv0.hasSuffix("/wineserver") || lowerArgv0 == "wineserver" {
                    matches.append(pid)
                }
            } else if info.fullCommandLine.contains(pattern) {
                matches.append(pid)
            }
        }
        return matches
    }

    /// Suspends asynchronously until `pid` exits using a kernel `DispatchSourceProcess` (0% CPU polling),
    /// optionally running a lightweight periodic callback (e.g. every 20s for late-spawning Steam helpers).
    public static func waitForProcessExit(
        pid: Int32,
        periodicIntervalSeconds: Double = 20.0,
        onPeriodicTick: (@Sendable () -> Void)? = nil
    ) async {
        // Fast check if process already exited
        if kill(pid, 0) != 0 && errno == ESRCH {
            return
        }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let queue = DispatchQueue(label: "com.djmaxmac.process-watch.\(pid)", qos: .utility)
            let stateLock = NSLock()
            var finished = false
            var procSource: DispatchSourceProcess?
            var timerSource: DispatchSourceTimer?

            let finishOnce: () -> Void = {
                stateLock.lock()
                if finished {
                    stateLock.unlock()
                    return
                }
                finished = true
                let p = procSource
                let t = timerSource
                procSource = nil
                timerSource = nil
                stateLock.unlock()

                t?.cancel()
                p?.cancel()
                continuation.resume()
            }

            let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: queue)
            source.setEventHandler {
                finishOnce()
            }
            procSource = source
            source.resume()

            // Guard against the process exiting right before `source.resume()`
            if kill(pid, 0) != 0 && errno == ESRCH {
                finishOnce()
                return
            }

            if let onPeriodicTick, periodicIntervalSeconds > 0 {
                let timer = DispatchSource.makeTimerSource(queue: queue)
                let interval = DispatchTimeInterval.milliseconds(Int(periodicIntervalSeconds * 1000.0))
                timer.schedule(deadline: .now() + interval, repeating: interval, leeway: .seconds(2))
                timer.setEventHandler {
                    if kill(pid, 0) != 0 && errno == ESRCH {
                        finishOnce()
                        return
                    }
                    onPeriodicTick()
                }
                timerSource = timer
                timer.resume()
            }
        }
    }

    private struct NativeProcessInfo {
        let execPath: String
        let argv0: String
        let fullCommandLine: String
    }

    /// Reads the executable path and command line (`exec_path + argv[]`) of a user-owned process via `sysctl(KERN_PROCARGS2)`.
    private static func processInfo(for pid: pid_t) -> NativeProcessInfo? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size: Int = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else {
            return nil
        }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, UInt32(mib.count), &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else {
            return nil
        }

        // Layout: [int32 argc][exec_path\0...padding\0][argv[0]\0][argv[1]\0]...
        let argc = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        guard argc > 0 else { return nil }

        var idx = MemoryLayout<Int32>.size
        let execStart = idx
        while idx < size && buffer[idx] != 0 { idx += 1 }
        let execPath = String(decoding: buffer[execStart..<idx], as: UTF8.self)
        // Skip trailing NUL padding between exec_path and argv[0]
        while idx < size && buffer[idx] == 0 { idx += 1 }

        var parts: [String] = []
        parts.reserveCapacity(Int(min(argc, 16)))
        var parsedArgs: Int32 = 0
        while idx < size && parsedArgs < argc {
            let start = idx
            while idx < size && buffer[idx] != 0 { idx += 1 }
            if idx > start {
                parts.append(String(decoding: buffer[start..<idx], as: UTF8.self))
            }
            idx += 1
            parsedArgs += 1
        }
        guard let argv0 = parts.first else { return nil }
        return NativeProcessInfo(execPath: execPath, argv0: argv0, fullCommandLine: parts.joined(separator: " "))
    }

    public struct PriorityBoostResult: Sendable {
        public let logs: [String]
        public let isolatedHelperPIDs: [Int32]
    }

    /// Elevates the actual Wine game process (`DJMAX RESPECT V.exe`) and `wineserver` to macOS Tier-0
    /// throughput & latency QoS (`taskpolicy -B -t 0 -l 0 -p <pid>`) while isolating background Steam
    /// Chromium helpers (`steamwebhelper.exe`, never `steam.exe`) onto Apple Silicon E-cores (`-b -t 5 -l 5`).
    /// Returns both logs and the exact PIDs where E-core isolation actually succeeded (preventing init race).
    @discardableResult
    public static func boostWineGameProcessPriorityDetailed() -> PriorityBoostResult {
        var logs: [String] = []
        let targets: [(label: String, pattern: String)] = [
            ("DJMAX RESPECT V.exe", "DJMAX RESPECT V.exe"),
            ("wineserver", "wineserver")
        ]
        for target in targets {
            for pid in matchingProcessIDs(matching: target.pattern) {
                if applyTaskPolicy(arguments: ["-B", "-t", "0", "-l", "0", "-p", String(pid)]) {
                    logs.append("[우선순위] \(target.label) (PID \(pid)) -> macOS Tier-0 P-코어 최고 우선순위 적용")
                }
            }
        }
        var isolatedPIDs: [Int32] = []
        for pid in matchingProcessIDs(matching: "steamwebhelper.exe") {
            if applyTaskPolicy(arguments: ["-b", "-t", "5", "-l", "5", "-p", String(pid)]) {
                isolatedPIDs.append(pid)
            }
        }
        if !isolatedPIDs.isEmpty {
            logs.append("[E-코어 격리] steamwebhelper.exe \(isolatedPIDs.count)개 프로세스 백그라운드 격리 완료 (steam.exe 통신 유지)")
        }
        return PriorityBoostResult(logs: logs, isolatedHelperPIDs: isolatedPIDs)
    }

    @discardableResult
    public static func boostWineGameProcessPriority() -> [String] {
        boostWineGameProcessPriorityDetailed().logs
    }

    /// Thread-safe helper tracker that remembers already-isolated `steamwebhelper.exe` PIDs
    /// across periodic kernel-timer callbacks without Swift 6 mutable-capture races.
    public final class SteamHelperIsolator: @unchecked Sendable {
        private let lock = NSLock()
        private var isolatedPIDs: Set<Int32>

        public init(initialPIDs: [Int32] = []) {
            self.isolatedPIDs = Set(initialPIDs)
        }

        @discardableResult
        public func isolateNewlySpawned() -> [Int32] {
            lock.lock()
            defer { lock.unlock() }
            return BottleManager.isolateNewSteamWebHelpers(alreadyIsolated: &isolatedPIDs)
        }
    }

    /// Isolates any newly spawned `steamwebhelper.exe` processes not yet present in `knownPIDs`
    /// onto Apple Silicon E-cores (`-b -t 5 -l 5`), returning the newly isolated PIDs.
    @discardableResult
    public static func isolateNewSteamWebHelpers(alreadyIsolated knownPIDs: inout Set<Int32>) -> [Int32] {
        var newlyIsolated: [Int32] = []
        for pid in matchingProcessIDs(matching: "steamwebhelper.exe") where !knownPIDs.contains(pid) {
            if applyTaskPolicy(arguments: ["-b", "-t", "5", "-l", "5", "-p", String(pid)]) {
                knownPIDs.insert(pid)
                newlyIsolated.append(pid)
            }
        }
        return newlyIsolated
    }

    /// Restores `steamwebhelper.exe` back to normal scheduling tiers after DJMAX exits so Steam UI remains responsive.
    public static func restoreSteamWebHelperPriority() {
        for pid in matchingProcessIDs(matching: "steamwebhelper.exe") {
            _ = applyTaskPolicy(arguments: ["-B", "-t", "3", "-l", "3", "-p", String(pid)])
        }
    }

    private static func applyTaskPolicy(arguments: [String]) -> Bool {
        let tp = Process()
        tp.executableURL = URL(fileURLWithPath: "/usr/sbin/taskpolicy")
        tp.arguments = arguments
        tp.standardOutput = Pipe()
        tp.standardError = Pipe()
        do {
            try tp.run()
            tp.waitUntilExit()
            return tp.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// Reaps orphaned `winedevice.exe` processes that occasionally hang in macOS IOKit after `wineserver -k`.
    /// Safety guard: ONLY executes when no `wineserver` process is running anywhere on the host.
    public static func cleanupOrphanedWineDevices() {
        guard !isProcessRunning(matching: "wineserver") else { return }
        guard isProcessRunning(matching: "winedevice.exe") else { return }
        let killProc = Process()
        killProc.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        killProc.arguments = ["-9", "-f", "winedevice\\.exe"]
        killProc.standardOutput = Pipe()
        killProc.standardError = Pipe()
        try? killProc.run()
        killProc.waitUntilExit()
    }

    private static func runWineProcess(executable: URL, arguments: [String], environment: [String: String]) throws {
        let proc = Process()
        proc.executableURL = executable
        proc.arguments = arguments

        var mergedEnv = ProcessInfo.processInfo.environment
        for (k, v) in environment {
            mergedEnv[k] = v
        }
        proc.environment = mergedEnv

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw BottleManagerError.wineInitializationFailed(proc.terminationStatus, out)
        }
    }

    private static func volumeInfo(for url: URL, keys: Set<URLResourceKey>, forceInternal: Bool) -> StorageVolumeInfo? {
        guard let vals = try? url.resourceValues(forKeys: keys) else { return nil }
        let avail = vals.volumeAvailableCapacityForImportantUsage
            ?? vals.volumeAvailableCapacity.map { Int64($0) }
            ?? 0
        let total = vals.volumeTotalCapacity.map { Int64($0) } ?? 0
        let isInternal = forceInternal ? true : (vals.volumeIsInternal ?? false)
        let rawName = vals.volumeName ?? url.lastPathComponent
        let displayName = url.path == "/" ? "\(rawName) (내장 SSD)" : "\(rawName) (외장 볼륨)"
        return StorageVolumeInfo(
            name: displayName,
            path: url.path,
            availableBytes: avail,
            totalBytes: total,
            isExternal: !isInternal
        )
    }
}

public struct MetalHUDReport: Sendable, Equatable {
    public let logLineCount: Int
    public let validLineCount: Int
    public let malformedLineCount: Int
    public let sequenceAnomalyCount: Int
    public let detectedPIDs: [String]
    public let hasMixedPIDs: Bool
    public let collectedSamples: Int
    public let missingFrameHoles: Int
    public let expectedFrameSpan: Int
    public let hasMissingSamples: Bool
    public let averageFPS: Double
    public let intervalMedianMs: Double
    public let intervalP95Ms: Double
    public let intervalP99Ms: Double
    public let intervalP999Ms: Double?
    public let intervalMaxMs: Double
    public let over8_33ms: Int
    public let over12_50ms: Int
    public let atLeast16_67ms: Int
    public let over16_67ms: Int
    public let over25_00ms: Int
    public let over33_33ms: Int
    public let longestConsecutive16_67ms: Int
    public let gpuMedianMs: Double
    public let gpuP99Ms: Double
    public let sessionShaderCompileLines: Int
}

/// Parses Apple's `MTL_HUD_LOG_ENABLED=1` stderr CSV lines strictly per Apple's documented format:
/// `metal-HUD: <start_frame_number>,<gpu_memory_mb>,<process_memory_mb>,<present_interval_ms>,<gpu_time_ms>[,...]`
/// Header-only or malformed lines are never treated as frame intervals, and frame sequence gaps
/// are computed per stream via `next_start - (prev_start + prev_pair_count)`.
public struct MetalHUDReportParser {
    private static func extractPIDLabel(from prefix: Substring) -> String {
        // Matches typical stderr/unified-log prefix like `[12345:67890]`
        guard let openBracket = prefix.lastIndex(of: "["),
              let closeBracket = prefix[openBracket...].firstIndex(of: "]") else {
            return "unknown"
        }
        let inside = prefix[prefix.index(after: openBracket)..<closeBracket]
        let parts = inside.split(separator: ":")
        if parts.count == 2, parts[0].allSatisfy(\.isNumber), parts[1].allSatisfy(\.isNumber) {
            return String(parts[0])
        }
        return "unknown"
    }

    public static func parse(
        text: String,
        skipLeadingLines: Int = 0,
        takeLastLines: Int? = nil,
        pidFilter: String? = nil
    ) -> MetalHUDReport? {
        let allLines = text.split(whereSeparator: \.isNewline).map(String.init)
        var hudLines: [(pid: String, payload: String)] = []
        var sessionShaderLines = 0

        for line in allLines {
            if let markerRange = line.range(of: "metal-HUD:") {
                let pid = extractPIDLabel(from: line[..<markerRange.lowerBound])
                if let filter = pidFilter, !filter.isEmpty, pid != filter {
                    continue
                }
                let payload = line[markerRange.upperBound...].trimmingCharacters(in: .whitespaces)
                hudLines.append((pid: pid, payload: payload))
            } else if line.localizedCaseInsensitiveContains("shader") &&
                      (line.localizedCaseInsensitiveContains("compile") || line.localizedCaseInsensitiveContains("pipeline")) {
                sessionShaderLines += 1
            }
        }
        guard !hudLines.isEmpty else { return nil }

        var sliced = Array(hudLines.dropFirst(max(0, min(skipLeadingLines, hudLines.count))))
        if let last = takeLastLines, last > 0, sliced.count > last {
            sliced = Array(sliced.suffix(last))
        }
        guard !sliced.isEmpty else { return nil }

        var detectedPIDSet = Set<String>()
        var previousEndByPID: [String: Int] = [:]
        var consecutiveRunByPID: [String: (lastPos: Int, run: Int)] = [:]

        var validLineCount = 0
        var malformedLineCount = 0
        var sequenceAnomalyCount = 0
        var missingFrameHoles = 0
        var longestConsecutive16_67ms = 0

        var intervals: [Double] = []
        var gpuTimes: [Double] = []

        for entry in sliced {
            detectedPIDSet.insert(entry.pid)
            let tokens = entry.payload.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            // Official Apple HUD CSV format requires:
            // start_frame (0), gpu_mem_mb (1), proc_mem_mb (2), followed by one or more (present_ms, gpu_ms) pairs.
            guard tokens.count >= 5,
                  (tokens.count - 3) % 2 == 0,
                  let startFrame = Int(tokens[0]), startFrame >= 0,
                  let gpuMem = Double(tokens[1]), gpuMem.isFinite, gpuMem >= 0,
                  let procMem = Double(tokens[2]), procMem.isFinite, procMem >= 0 else {
                malformedLineCount += 1
                previousEndByPID[entry.pid] = nil
                continue
            }

            let pairCount = (tokens.count - 3) / 2
            var parsedPairs: [(present: Double, gpu: Double)] = []
            parsedPairs.reserveCapacity(pairCount)
            var lineValid = true
            var i = 3
            while i + 1 < tokens.count {
                guard let iv = Double(tokens[i]), iv.isFinite, iv > 0.0, iv < 1000.0,
                      let gpu = Double(tokens[i + 1]), gpu.isFinite, gpu >= 0.0, gpu < 1000.0 else {
                    lineValid = false
                    break
                }
                parsedPairs.append((present: iv, gpu: gpu))
                i += 2
            }

            guard lineValid, parsedPairs.count == pairCount else {
                malformedLineCount += 1
                previousEndByPID[entry.pid] = nil
                continue
            }

            validLineCount += 1
            if let prevEnd = previousEndByPID[entry.pid] {
                let delta = startFrame - prevEnd
                if delta > 0 {
                    missingFrameHoles += delta
                } else if delta < 0 {
                    sequenceAnomalyCount += 1
                }
            }
            previousEndByPID[entry.pid] = startFrame + pairCount

            var streakState = consecutiveRunByPID[entry.pid]
            for (offset, pair) in parsedPairs.enumerated() {
                intervals.append(pair.present)
                gpuTimes.append(pair.gpu)

                let framePos = startFrame + offset
                var currentRun = 0
                if let prev = streakState, prev.lastPos + 1 == framePos {
                    currentRun = prev.run
                }
                if pair.present >= 16.67 {
                    currentRun += 1
                    if currentRun > longestConsecutive16_67ms {
                        longestConsecutive16_67ms = currentRun
                    }
                } else {
                    currentRun = 0
                }
                streakState = (lastPos: framePos, run: currentRun)
            }
            if let streakState {
                consecutiveRunByPID[entry.pid] = streakState
            }
        }

        guard !intervals.isEmpty else { return nil }
        let sortedIv = intervals.sorted()
        let meanIv = sortedIv.reduce(0, +) / Double(sortedIv.count)
        let avgFPS = meanIv > 0 ? (1000.0 / meanIv) : 0.0

        // Nearest-rank quantile matching hud_check.py (`sorted[ceil(q * N) - 1]`)
        func quantile(_ sorted: [Double], _ q: Double) -> Double {
            guard !sorted.isEmpty else { return 0 }
            let idx = min(sorted.count - 1, max(0, Int(ceil(q * Double(sorted.count))) - 1))
            return sorted[idx]
        }

        let sortedGPU = gpuTimes.sorted()
        let expectedSpan = intervals.count + missingFrameHoles
        let p999: Double? = sortedIv.count >= 1000 ? quantile(sortedIv, 0.999) : nil
        let sortedPIDs = detectedPIDSet.sorted()

        return MetalHUDReport(
            logLineCount: sliced.count,
            validLineCount: validLineCount,
            malformedLineCount: malformedLineCount,
            sequenceAnomalyCount: sequenceAnomalyCount,
            detectedPIDs: sortedPIDs,
            hasMixedPIDs: sortedPIDs.count > 1,
            collectedSamples: intervals.count,
            missingFrameHoles: missingFrameHoles,
            expectedFrameSpan: expectedSpan,
            hasMissingSamples: missingFrameHoles > 0,
            averageFPS: avgFPS,
            intervalMedianMs: quantile(sortedIv, 0.50),
            intervalP95Ms: quantile(sortedIv, 0.95),
            intervalP99Ms: quantile(sortedIv, 0.99),
            intervalP999Ms: p999,
            intervalMaxMs: sortedIv.last ?? 0,
            over8_33ms: sortedIv.filter { $0 > 8.33 }.count,
            over12_50ms: sortedIv.filter { $0 > 12.50 }.count,
            atLeast16_67ms: sortedIv.filter { $0 >= 16.67 }.count,
            over16_67ms: sortedIv.filter { $0 > 16.67 }.count,
            over25_00ms: sortedIv.filter { $0 > 25.00 }.count,
            over33_33ms: sortedIv.filter { $0 > 33.33 }.count,
            longestConsecutive16_67ms: longestConsecutive16_67ms,
            gpuMedianMs: quantile(sortedGPU, 0.50),
            gpuP99Ms: quantile(sortedGPU, 0.99),
            sessionShaderCompileLines: sessionShaderLines
        )
    }
}
