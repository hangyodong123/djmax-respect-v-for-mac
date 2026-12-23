import SwiftUI
import AppKit
import CoreGraphics
import DJMAXCore

@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var hardware: HardwareProfile
    @Published var config: LauncherConfig
    @Published var engineStatus: EngineStatus?
    @Published var audioTelemetry: AudioDeviceTelemetry?
    @Published var isSteamInstalled: Bool = false
    @Published var isBusy: Bool = false
    @Published var isGameRunning: Bool = false
    @Published var engineInstallPhase: String?
    @Published var engineInstallFraction: Double?
    @Published var showAdvancedSettings: Bool = false
    @Published var showInGameGuidePopover: Bool = false
    @Published var consoleLogs: [String] = []
    private var activeActivityToken: NSObjectProtocol?
    private var powerStateObserver: NSObjectProtocol?
    private var audioDeviceObserver: AudioOutputDeviceObserver?
    private var appActivationObserver: NSObjectProtocol?

    init() {
        let detected = HardwareDetector.detectCurrentMac()
        self.hardware = detected

        let hasSavedConfig = FileManager.default.fileExists(atPath: LauncherPaths.configFileURL.path)
        var loaded = LauncherPaths.loadConfig()
        if !hasSavedConfig || loaded.playMode != .custom {
            loaded.applyPlayMode(loaded.playMode, hardware: detected)
        }
        self.config = loaded
        try? LauncherPaths.saveConfig(loaded)

        appendLog("하드웨어 자동 감지 완료: \(detected.summaryText)")
        refreshTelemetry()

        powerStateObserver = NotificationCenter.default.addObserver(
            forName: NSNotification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.hardware = HardwareDetector.detectCurrentMac()
                if self.config.playMode == .autoOptimal {
                    self.config.applyPlayMode(.autoOptimal, hardware: self.hardware)
                    self.saveConfig()
                }
                let hzLabel = self.config.targetRefreshRate > 0 ? "\(self.config.targetRefreshRate)Hz" : "제한 없음"
                self.appendLog(self.hardware.isLowPowerMode
                    ? "[전원] macOS 저전력 모드 감지됨 -> 자동 최적 모드 60Hz · 128 Samples로 조정"
                    : "[전원] macOS 저전력 모드 해제됨 -> 자동 최적 모드 \(hzLabel) · \(self.config.latencyPreset.audioPeriodFrames) Samples로 복귀")
            }
        }

        audioDeviceObserver = AudioOutputDeviceObserver { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.audioTelemetry = try? AudioOptimizer.probeDefaultOutputDevice()
                if let audio = self.audioTelemetry {
                    let suffix = audio.isBluetooth ? " (블루투스 지연 주의)" : String(format: " (%.1fms)", audio.totalEstimatedLatencyMs)
                    self.appendLog("[오디오 변경] 출력 장치 감지: \(audio.deviceName)\(suffix)")
                }
                if self.isGameRunning {
                    let hotplugLogs = WatchdogGuard.recordAndOptimizeHotPluggedAudioDevice(config: self.config)
                    hotplugLogs.forEach { self.appendLog($0) }
                }
            }
        }
    }

    /// Creates a SwiftUI Binding that only marks `.custom` on direct user interaction,
    /// preventing programmatic preset updates from falsely reverting the selected PlayMode card.
    func customBinding<T>(_ keyPath: WritableKeyPath<LauncherConfig, T>) -> Binding<T> {
        Binding(
            get: { self.config[keyPath: keyPath] },
            set: { newValue in
                self.config[keyPath: keyPath] = newValue
                self.config.playMode = .custom
                self.saveConfig()
            }
        )
    }

    func engineTrackBinding() -> Binding<EngineTrack> {
        Binding(
            get: { self.config.engineTrack },
            set: { newTrack in
                self.config.engineTrack = newTrack
                if newTrack == .stockBaseline {
                    // Baseline engine does not ship MacCoreASIO or the custom low-latency CoreAudio/winemac patches
                    self.config.audioBackend = .tunedCoreAudioWASAPI
                    self.config.rawKeyFastpath = false
                } else {
                    self.config.rawKeyFastpath = true
                }
                self.config.playMode = .custom
                self.saveConfig()
            }
        )
    }

    func directBinding<T>(_ keyPath: WritableKeyPath<LauncherConfig, T>) -> Binding<T> {
        Binding(
            get: { self.config[keyPath: keyPath] },
            set: { newValue in
                self.config[keyPath: keyPath] = newValue
                self.saveConfig()
            }
        )
    }

    func selectPlayMode(_ mode: PlayMode) {
        hardware = HardwareDetector.detectCurrentMac()
        config.applyPlayMode(mode, hardware: hardware)
        saveConfig()
        let hzLabel = config.targetRefreshRate > 0 ? "\(config.targetRefreshRate)Hz" : "제한 없음"
        appendLog("[\(mode.title)] 적용 -> 버퍼 \(config.latencyPreset.audioPeriodFrames) Samples, 주사율 \(hzLabel), \(config.audioBackend == .macCoreASIO ? "MacCoreASIO" : "WASAPI")")
    }

    func markCustomAndSave() {
        config.playMode = .custom
        saveConfig()
    }

    func saveConfig() {
        do {
            try LauncherPaths.saveConfig(config)
        } catch {
            appendLog("[오류] 설정 저장 실패: \(error.localizedDescription)")
        }
    }

    func refreshTelemetry() {
        hardware = HardwareDetector.detectCurrentMac()
        audioTelemetry = try? AudioOptimizer.probeDefaultOutputDevice()
        let steamExe = BottleManager.steamExecutableURL(bottleRootPath: config.bottleRootPath)
        isSteamInstalled = FileManager.default.fileExists(atPath: steamExe.path)

        Task.detached {
            let status = EngineManager.inspectStatus()
            await MainActor.run {
                self.engineStatus = status
            }
        }
    }

    func chooseExternalLibraryFolder() {
        let panel = NSOpenPanel()
        panel.title = "DJMAX RESPECT V (Steam 라이브러리) 저장 폴더 선택"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let selectedURL = panel.url {
            let target = selectedURL.appendingPathComponent("DJMAXSteamApps", isDirectory: true)
            config.steamLibraryPath = target.path
            saveConfig()
            let bottleURL = URL(fileURLWithPath: config.bottleRootPath, isDirectory: true)
            do {
                let linkMsg = try BottleManager.configureSteamLibraryStorage(bottleURL: bottleURL, targetSteamLibraryPath: target.path)
                appendLog(linkMsg)
            } catch {
                appendLog("[Storage 오류] \(error.localizedDescription)")
            }
            refreshTelemetry()
        }
    }

    func resetToInternalLibraryFolder() {
        config.steamLibraryPath = LauncherPaths.defaultSteamLibraryURL.path
        saveConfig()
        let bottleURL = URL(fileURLWithPath: config.bottleRootPath, isDirectory: true)
        do {
            let linkMsg = try BottleManager.configureSteamLibraryStorage(bottleURL: bottleURL, targetSteamLibraryPath: config.steamLibraryPath)
            appendLog(linkMsg)
        } catch {
            appendLog("[Storage 오류] \(error.localizedDescription)")
        }
        refreshTelemetry()
    }

    var isEngineReady: Bool {
        engineStatus?.patchedWineAvailable == true || engineStatus?.baselineWineAvailable == true
    }

    /// One-click prebuilt custom engine installer from GitHub Releases (no Homebrew or terminal required).
    func installPrebuiltEngine() {
        guard !isBusy && !isGameRunning else { return }
        saveConfig()
        isBusy = true
        engineInstallPhase = "저지연 엔진 다운로드 준비 중..."
        engineInstallFraction = 0.02
        appendLog("GitHub 릴리즈에서 커스텀 저지연 엔진(Wine + DXMT + MacCoreASIO) 원클릭 설치 시작...")

        let onProgress: @Sendable (EngineInstallProgress) -> Void = { [weak self] progress in
            Task { @MainActor [weak self] in
                self?.engineInstallPhase = progress.phase
                self?.engineInstallFraction = progress.fraction
            }
        }
        Task { [weak self] in
            do {
                let logs = try await EngineManager.downloadAndInstallPrebuiltEngine(progress: onProgress)
                guard let self else { return }
                logs.forEach { self.appendLog($0) }
            } catch {
                self?.appendLog("[엔진 설치 오류] \(error.localizedDescription)")
            }
            self?.engineInstallPhase = nil
            self?.engineInstallFraction = nil
            self?.isBusy = false
            self?.refreshTelemetry()
        }
    }

    /// One-click initial setup: ensures Bottle is provisioned and installs Steam if missing.
    func setupBottleAndSteam() {
        guard !isBusy else { return }
        saveConfig()
        isBusy = true
        let snapshot = config
        appendLog("전용 Bottle 최적화 세팅 및 정품 Steam 설치 시작...")

        Task {
            do {
                let bottleLogs = try await Task.detached {
                    try BottleManager.provisionBottle(config: snapshot)
                }.value
                bottleLogs.forEach { appendLog($0) }

                let steamLogs = try await BottleManager.downloadAndInstallSteam(config: snapshot)
                steamLogs.forEach { appendLog($0) }
            } catch {
                appendLog("[오류] \(error.localizedDescription)")
            }
            isBusy = false
            refreshTelemetry()
        }
    }

    func initializeBottleOnly() {
        guard !isBusy else { return }
        saveConfig()
        isBusy = true
        let snapshot = config
        appendLog("Bottle 최적화 레지스트리 및 DXMT 설정 재적용 중...")

        Task.detached {
            do {
                let logs = try BottleManager.provisionBottle(config: snapshot)
                await MainActor.run {
                    logs.forEach { self.appendLog($0) }
                    self.isBusy = false
                    self.refreshTelemetry()
                }
            } catch {
                await MainActor.run {
                    self.appendLog("[오류] \(error.localizedDescription)")
                    self.isBusy = false
                }
            }
        }
    }

    func launchGame(steamOnly: Bool) {
        guard !isBusy && !isGameRunning else { return }
        saveConfig()
        isGameRunning = true
        let snapshot = config

        // Only lock out Korean IME & engage low-latency audio guard during actual DJMAX gameplay,
        // keeping Korean/English typing free when opening Steam just for login or downloading!
        if !steamOnly {
            let optLogs = WatchdogGuard.applySessionOptimizations(config: snapshot)
            optLogs.forEach { appendLog($0) }
            let access = InputOptimizer.detectAccessibilityKeyInterference()
            if access.stickyKeys || access.slowKeys {
                appendLog("[키보드 주의] macOS 손쉬운 사용 \(access.stickyKeys ? "고정 키(Shift 5회)" : "")\(access.stickyKeys && access.slowKeys ? " · " : "")\(access.slowKeys ? "느린 키" : "")가 켜져 있습니다. 사이드 트랙/동시입력 간섭 시 시스템 설정에서 해제해 주세요.")
            }
            refreshTelemetry()
            // Custom patched engine acquires NSActivityLatencyCritical directly inside DJMAX RESPECT V.exe,
            // so only hold a launcher-side activity token when running stock Baseline or fastpath-off.
            if snapshot.engineTrack == .stockBaseline || !snapshot.rawKeyFastpath {
                activeActivityToken = InputOptimizer.beginLatencyCriticalActivity()
            }
        }
        do {
            let proc = try BottleManager.launchDJMAX(config: snapshot, launchSteamOnly: steamOnly)
            appendLog(steamOnly ? "[Steam] Steam 클라이언트 실행됨 (PID \(proc.processIdentifier))" : "[DJMAX] 저지연 부스터 적용 및 DJMAX RESPECT V 실행됨 (PID \(proc.processIdentifier))")

            Task { @MainActor [weak self] in
                await self?.monitorRunningSession(launcherProc: proc, steamOnly: steamOnly)
            }
        } catch {
            appendLog("[실행 오류] \(error.localizedDescription)")
            let restoreLogs = WatchdogGuard.recoverIfNeeded()
            restoreLogs.forEach { appendLog($0) }
            if let token = activeActivityToken {
                InputOptimizer.endLatencyCriticalActivity(token)
                activeActivityToken = nil
            }
            isGameRunning = false
            refreshTelemetry()
        }
    }

    private func monitorRunningSession(launcherProc: Process, steamOnly: Bool) async {
        // When Steam is already running, `steam.exe -applaunch 960170` hands off via IPC and exits in ~1s.
        // Wait for the actual target process (DJMAX RESPECT V.exe or steam.exe) to finish before restoring IME/QoS!
        var didHideLauncher = false
        if steamOnly {
            var activatedSteam = false
            while launcherProc.isRunning || BottleManager.isProcessRunning(matching: "steam.exe") {
                if !activatedSteam, let steamPID = BottleManager.matchingProcessIDs(matching: "steam.exe").first {
                    activateWineProcess(pid: steamPID)
                    activatedSteam = true
                }
                // If the user launches DJMAX directly from inside the Steam UI, automatically apply
                // the full low-latency booster (Watchdog, ABC lock, Tier-0 P-core, E-core isolation)!
                if let directGamePID = BottleManager.matchingProcessIDs(matching: "DJMAX RESPECT V.exe").first {
                    appendLog("[DJMAX] Steam 내부 실행 감지 (PID \(directGamePID)) -> 저지연 부스터 자동 적용")
                    let optLogs = WatchdogGuard.applySessionOptimizations(config: config)
                    optLogs.forEach { appendLog($0) }
                    if config.engineTrack == .stockBaseline || !config.rawKeyFastpath {
                        activeActivityToken = InputOptimizer.beginLatencyCriticalActivity()
                    }
                    let boost = BottleManager.boostWineGameProcessPriorityDetailed()
                    boost.logs.forEach { appendLog($0) }
                    let isolator = BottleManager.SteamHelperIsolator(initialPIDs: boost.isolatedHelperPIDs)
                    await waitForMainWindow(of: directGamePID, maxWaitSeconds: 15)
                    startGameFocusIMELock(gamePID: directGamePID)
                    activateWineProcess(pid: directGamePID)
                    var hidForDirectLaunch = false
                    if config.hideOtherAppsOnLaunch {
                        hideBackgroundAppsForGameplay()
                        NSApp.hide(nil)
                        hidForDirectLaunch = true
                    }
                    await BottleManager.waitForProcessExit(pid: directGamePID, periodicIntervalSeconds: 20.0) { [weak self] in
                        let newlyIsolated = isolator.isolateNewlySpawned()
                        if !newlyIsolated.isEmpty {
                            Task { @MainActor [weak self] in
                                self?.appendLog("[E-코어 격리] 추가 실행된 steamwebhelper.exe \(newlyIsolated.count)개 백그라운드 격리 완료")
                            }
                        }
                    }
                    stopGameFocusIMELock()
                    let restoreLogs = WatchdogGuard.recoverIfNeeded()
                    restoreLogs.forEach { appendLog($0) }
                    BottleManager.restoreSteamWebHelperPriority()
                    if let token = activeActivityToken {
                        InputOptimizer.endLatencyCriticalActivity(token)
                        activeActivityToken = nil
                    }
                    if hidForDirectLaunch {
                        NSApp.unhide(nil)
                    }
                    refreshTelemetry()
                    appendLog("[DJMAX 종료] Steam 실행 세션의 macOS 오디오·키보드 입력기 설정이 복구되었습니다.")
                    continue
                }
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        } else {
            var gamePID: Int32?
            // Allow up to 120s in case Steam performs a client update before launching DJMAX
            for _ in 0..<120 {
                if let pid = BottleManager.matchingProcessIDs(matching: "DJMAX RESPECT V.exe").first {
                    gamePID = pid
                    break
                }
                if !launcherProc.isRunning && !BottleManager.isProcessRunning(matching: "steam.exe") {
                    break
                }
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            if let pid = gamePID {
                let boost = BottleManager.boostWineGameProcessPriorityDetailed()
                boost.logs.forEach { appendLog($0) }
                let isolator = BottleManager.SteamHelperIsolator(initialPIDs: boost.isolatedHelperPIDs)
                // Wait briefly until DJMAX actually creates its main game window before activating & hiding other apps,
                // so the game window reliably rises to the front and stays unobstructed for macOS Direct scanout.
                await waitForMainWindow(of: pid, maxWaitSeconds: 15)
                startGameFocusIMELock(gamePID: pid)
                activateWineProcess(pid: pid)
                if config.hideOtherAppsOnLaunch {
                    hideBackgroundAppsForGameplay()
                    NSApp.hide(nil)
                    didHideLauncher = true
                }
                // Kernel DispatchSource wait (0% CPU polling); only checks late-spawning Steam helpers every 20s via libproc
                await BottleManager.waitForProcessExit(pid: pid, periodicIntervalSeconds: 20.0) { [weak self] in
                    let newlyIsolated = isolator.isolateNewlySpawned()
                    if !newlyIsolated.isEmpty {
                        Task { @MainActor [weak self] in
                            self?.appendLog("[E-코어 격리] 추가 실행된 steamwebhelper.exe \(newlyIsolated.count)개 백그라운드 격리 완료")
                        }
                    }
                }
                stopGameFocusIMELock()
            } else {
                while launcherProc.isRunning {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }

        let restoreLogs = WatchdogGuard.recoverIfNeeded()
        restoreLogs.forEach { appendLog($0) }
        BottleManager.restoreSteamWebHelperPriority()
        BottleManager.cleanupOrphanedWineDevices()
        if let token = activeActivityToken {
            InputOptimizer.endLatencyCriticalActivity(token)
            activeActivityToken = nil
        }
        if didHideLauncher {
            NSApp.unhide(nil)
        }
        isGameRunning = false
        refreshTelemetry()
        appendLog(steamOnly ? "[Steam 종료] Steam 세션이 종료되었습니다." : "[세션 종료] macOS 오디오·키보드 입력기 설정이 원래대로 복구되었습니다.")
    }

    func previewSpecForMode(_ mode: PlayMode) -> String {
        var preview = config
        preview.applyPlayMode(mode, hardware: hardware)
        let frames = preview.latencyPreset.audioPeriodFrames
        let ms = String(format: "%.2fms", (Double(frames) / 48_000.0) * 1000.0)
        let hz = preview.targetRefreshRate > 0 ? "\(preview.targetRefreshRate)Hz" : "무제한"
        return "\(frames) Samples (\(ms)) · \(hz) 직결"
    }

    private func waitForMainWindow(of pid: Int32, maxWaitSeconds: Int) async {
        let attempts = max(1, maxWaitSeconds * 2)
        for _ in 0..<attempts {
            if hasVisibleMainWindow(for: pid) {
                return
            }
            if !BottleManager.isProcessRunning(matching: "DJMAX RESPECT V.exe") {
                return
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    private func hasVisibleMainWindow(for pid: Int32) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        for w in list {
            guard let ownerPID = w["kCGWindowOwnerPID"] as? Int32, ownerPID == pid,
                  let layer = w["kCGWindowLayer"] as? Int, layer == 0,
                  let bounds = w["kCGWindowBounds"] as? [String: Any],
                  let width = bounds["Width"] as? Double, width >= 640 else {
                continue
            }
            return true
        }
        return false
    }

    /// Re-locks the macOS input source back to ABC whenever DJMAX regains focus after Cmd+Tab
    /// (e.g. after typing Korean in KakaoTalk or Chrome), with zero background polling.
    private func startGameFocusIMELock(gamePID: Int32) {
        stopGameFocusIMELock()
        guard config.lockASCIIInputSource else { return }
        appActivationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier == gamePID else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self, self.config.lockASCIIInputSource else { return }
                if !InputOptimizer.isCurrentInputSourceASCII() {
                    if (try? InputOptimizer.lockToASCIIInputSource()) != nil {
                        self.appendLog("[Input] 게임 창 복귀 감지 -> 영문(ABC) 입력기 자동 재고정")
                    }
                }
            }
        }
    }

    private func stopGameFocusIMELock() {
        if let observer = appActivationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            appActivationObserver = nil
        }
    }

    private func activateWineProcess(pid: Int32) {
        guard let target = NSRunningApplication(processIdentifier: pid) else { return }
        NSApp.yieldActivation(to: target)
        target.activate(options: [.activateAllWindows])
    }

    private func hideBackgroundAppsForGameplay() {
        let myPID = ProcessInfo.processInfo.processIdentifier
        var hiddenCount = 0
        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  app.processIdentifier != myPID,
                  !app.isHidden else { continue }
            let name = (app.localizedName ?? "").lowercased()
            let bundle = (app.bundleIdentifier ?? "").lowercased()
            if name.contains("wine") || name.contains("steam") || name.contains("djmax") ||
               bundle.contains("wine") || bundle.contains("steam") || bundle.contains("djmax") {
                continue
            }
            if app.hide() {
                hiddenCount += 1
            }
        }
        if hiddenCount > 0 {
            appendLog("[화면 최적화] 백그라운드 앱 \(hiddenCount)개 창 숨김 (앱 종료 없음 · WindowServer 부하 감소)")
        }
    }

    private func appendLog(_ message: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        consoleLogs.append("[\(formatter.string(from: Date()))] \(message)")
    }
}

struct ContentView: View {
    @StateObject private var vm = LauncherViewModel()

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    detectedHardwareBanner
                    modeSelectionSection
                    quickSetupOrReadyCard
                    advancedSettingsDisclosure
                }
                .padding(24)
            }

            Divider()
            primaryLaunchBar
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("DJMAX Mac Launcher")
                        .font(.title2.bold())
                    Text("Apple Silicon Dedicated")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.15))
                        .clipShape(Capsule())
                }
                Text("맥북 사양과 주사율을 자동 감지하여 디제이맥스 최적의 싱크·입력 환경을 구성합니다")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                vm.showInGameGuidePopover.toggle()
            } label: {
                Label("인게임 권장 세팅", systemImage: "lightbulb")
            }
            .help("디제이맥스 F10 설정 메뉴에서 맞추면 좋은 화면·사운드·입력 권장 조합을 확인합니다.")
            .popover(isPresented: $vm.showInGameGuidePopover, arrowEdge: .bottom) {
                inGameGuidePopoverView
            }

            Button {
                vm.refreshTelemetry()
            } label: {
                Label("새로고침", systemImage: "arrow.clockwise")
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }

    // MARK: - Detected Hardware Summary

    private var detectedHardwareBanner: some View {
        HStack(spacing: 12) {
            infoChip(
                icon: "cpu.fill",
                title: "감지된 맥 하드웨어",
                value: "\(vm.hardware.chipName) · \(vm.hardware.memoryGB)GB",
                ok: true
            )
            infoChip(
                icon: "display",
                title: "모니터 주사율",
                value: "\(vm.hardware.displayName) (\(vm.hardware.displayMaxRefreshHz)Hz)",
                ok: true
            )
            if let audio = vm.audioTelemetry {
                infoChip(
                    icon: audio.isBluetooth ? "earbuds" : "waveform",
                    title: "오디오 출력 (\(Int(audio.sampleRateHz / 1000))kHz)",
                    value: audio.isBluetooth ? "\(audio.deviceName) (블루투스 지연 주의)" : "\(audio.deviceName) (\(String(format: "%.1fms", audio.totalEstimatedLatencyMs)))",
                    ok: !audio.isBluetooth
                )
            }
        }
    }

    private func infoChip(icon: String, title: String, value: String, ok: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(ok ? Color.accentColor : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - 3 One-Click Mode Cards

    private var modeSelectionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("플레이 모드 선택")
                    .font(.headline)
                if vm.config.playMode == .custom {
                    Text("현재: 사용자 지정 (고급 설정 수동 조작됨)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.14))
                        .clipShape(Capsule())
                }
            }

            HStack(spacing: 14) {
                ForEach(PlayMode.primaryModes) { mode in
                    modeCard(mode)
                }
            }
        }
    }

    private func modeCard(_ mode: PlayMode) -> some View {
        let isSelected = vm.config.playMode == mode
        return Button {
            vm.selectPlayMode(mode)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: mode.iconName)
                        .font(.title2)
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary.opacity(0.4))
                }

                Text(mode.title)
                    .font(.headline)
                    .foregroundStyle(.primary)

                if mode == .autoOptimal && vm.hardware.isLowPowerMode {
                    Label("macOS 저전력 모드 켜짐 (60Hz 자동 조정)", systemImage: "battery.25")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }

                Text(mode.descriptionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 4)

                Text(vm.previewSpecForMode(mode))
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(isSelected ? Color.accentColor.opacity(0.16) : Color.secondary.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 165, alignment: .topLeading)
            .background(Color(nsColor: .controlBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isSelected ? 2 : 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .help(modeTooltip(for: mode))
    }

    private func modeTooltip(for mode: PlayMode) -> String {
        switch mode {
        case .autoOptimal:
            return "대부분의 플레이에 권장합니다. 64 Samples(약 3.58ms)와 주사율 제한 해제로 창모드 120fps·240fps에 최적화되어 있습니다."
        case .extremeJudgment:
            return "유선 이어폰·DAC 기록 경신용입니다. 32 Samples(약 2.92ms)로 64 대비 0.66ms 더 낮추지만 CPU 호출이 2배 늘어납니다."
        case .ecoBattery:
            return "배터리·저발열용입니다. 128 Samples와 60Hz 고정으로 전력 소모를 최소화합니다."
        case .custom:
            return "고급 설정에서 세부 값을 직접 조합한 상태입니다."
        }
    }

    // MARK: - In-Game Recommended Settings Popover

    private var inGameGuidePopoverView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("디제이맥스 인게임 권장 세팅 (F10)", systemImage: "slider.horizontal.below.rectangle")
                    .font(.headline)
                Spacer()
                Button("닫기") {
                    vm.showInGameGuidePopover = false
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }

            Text("맥북 120Hz(ProMotion) 실측 기준으로 노트 끊김과 입력 지연을 최소화한 조합입니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()

            guideRow(
                section: "DISPLAY (실측 최적 · 창모드 권장)",
                items: [
                    "디스플레이 모드: Windowed (창모드 · 전체화면 대비 판정 안정적)",
                    "해상도: 1800 x 1013 (14인치 맥북 프로 가로 1:1 권장)",
                    "초당 프레임 제한: 120 fps (저발열·기본) 또는 240 fps (최소 지연·부드러운 낙하)",
                    "런처 수동 주사율: '제한 없음' 유지"
                ]
            )

            guideRow(
                section: "SOUND (가장 중요)",
                items: [
                    "재생 장치: [ASIO] DJMAX Mac CoreASIO",
                    "유선 이어폰 또는 내장 스피커 사용 (블루투스 비권장)"
                ]
            )

            guideRow(
                section: "CONTROL",
                items: [
                    "입력 확인 빈도: 1000 (1ms) 또는 500",
                    "4000 (0.25ms)는 맥북 키보드 체감 이득 없이 발열만 증가"
                ]
            )

            guideRow(
                section: "macOS 집중 모드 (알림 끊김 차단)",
                items: [
                    "고급 설정의 '게임 중 방해 금지 모드 (단축어 연동)'을 켜면 게임 실행·종료에 맞춰 자동 ON/OFF 됩니다",
                    "단축어 앱에 '\(InputOptimizer.focusOnShortcutName)'(끔 때까지 켬)와 '\(InputOptimizer.focusOffShortcutName)'(끔) 2개만 만들어 두세요",
                    "단축어를 안 쓰실 때는 플레이 전 상단 제어 센터에서 방해 금지 모드를 직접 켜 두시면 됩니다"
                ]
            )

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("참고 팁")
                    .font(.caption.bold())
                Text("• 평소엔 '자동 최적 모드(64 Samples)'로 충분하며, 극한 모드(32 Samples)와의 소리 지연 차이는 0.66ms입니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("• 런처 수동 주사율(120 Hz)을 켜면 macOS 하드웨어 직결(Direct)이 풀려 합성(Composited, +8.3ms)으로 바뀌므로 반드시 '제한 없음'을 유지하세요.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("• 게임 창 위에 브라우저 팝업(PiP)이나 다른 창이 겹치면 직결(Direct)이 즉시 해제되므로 '다른 앱 창 숨기기'를 켜 두는 편이 유리합니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("• BGA는 켜도 GPU 부하가 1ms 미만이라 끊김 없이 유지할 수 있습니다.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(width: 410)
    }

    private func guideRow(section: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(section)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.accentColor)
            ForEach(items, id: \.self) { item in
                Text("• \(item)")
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Storage & Initial Engine / Steam Readiness Card

    private var quickSetupOrReadyCard: some View {
        let availGiB = BottleManager.queryAvailableGiB(at: vm.config.steamLibraryPath)
        let engineReady = vm.isEngineReady
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: !engineReady ? "shippingbox.and.arrow.backward.fill" : (vm.isSteamInstalled ? "checkmark.seal.fill" : "arrow.down.circle.fill"))
                    .font(.title2)
                    .foregroundStyle(!engineReady ? Color.accentColor : (vm.isSteamInstalled ? .green : .accentColor))

                VStack(alignment: .leading, spacing: 3) {
                    if !engineReady {
                        Text("1단계 (최초 1회): 디제이맥스 전용 저지연 엔진 설치")
                            .font(.subheadline.weight(.semibold))
                        Text(vm.engineInstallPhase ?? "터미널이나 컴파일 없이 GitHub에서 검증된 엔진(Wine + DXMT + MacCoreASIO)을 바로 받아 설치합니다.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(vm.isSteamInstalled ? "정품 Steam 연동 준비 완료" : "2단계 (최초 1회): Steam 설치 및 게임 저장 위치 확인")
                            .font(.subheadline.weight(.semibold))
                        Text(String(format: "게임 저장 위치 여유 공간: %.1f GiB (%@)",
                                    availGiB,
                                    vm.config.steamLibraryPath == LauncherPaths.defaultSteamLibraryURL.path ? "내장 기본 경로" : vm.config.steamLibraryPath))
                            .font(.caption)
                            .foregroundStyle(availGiB >= 115 ? Color.secondary : Color.orange)
                    }
                }

                Spacer()

                if !engineReady {
                    Button("원클릭 엔진 설치") {
                        vm.installPrebuiltEngine()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(vm.isBusy)
                } else {
                    Button("저장 폴더 변경 (외장 SSD)...") {
                        vm.chooseExternalLibraryFolder()
                    }

                    if !vm.isSteamInstalled {
                        Button("원클릭 Steam 설치") {
                            vm.setupBottleAndSteam()
                        }
                        .disabled(vm.isBusy)
                    }
                }
            }

            if let phase = vm.engineInstallPhase {
                VStack(alignment: .leading, spacing: 4) {
                    if let fraction = vm.engineInstallFraction {
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                    }
                    Text(phase)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Collapsible Expert / Debug Section

    private var advancedSettingsDisclosure: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    vm.showAdvancedSettings.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(vm.showAdvancedSettings ? 90 : 0))
                        .frame(width: 12)
                    Label("고급 설정 (전문가 / 디버그용)", systemImage: "gearshape.2")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if vm.showAdvancedSettings {
                VStack(alignment: .leading, spacing: 14) {
                Divider().padding(.vertical, 4)

                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("엔진 · 사운드 세부 제어")
                            .font(.subheadline.bold())

                        Picker("엔진 트랙", selection: vm.engineTrackBinding()) {
                            ForEach(EngineTrack.allCases) { track in
                                Text(track.displayName).tag(track)
                            }
                        }

                        let isBaseline = vm.config.engineTrack == .stockBaseline

                        Picker("오디오 백엔드", selection: vm.customBinding(\.audioBackend)) {
                            ForEach(AudioBackendMode.allCases) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .disabled(isBaseline)

                        Picker("세부 버퍼 수치", selection: vm.customBinding(\.latencyPreset)) {
                            ForEach(LatencyPreset.allCases) { preset in
                                Text(preset.displayName).tag(preset)
                            }
                        }
                        .disabled(isBaseline)

                        if isBaseline {
                            Label("Baseline 순정 엔진은 MacCoreASIO 및 커스텀 저지연 버퍼 패치를 지원하지 않아 WASAPI 기본값으로 고정됩니다.", systemImage: "info.circle")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Toggle("48,000 Hz 원음 샘플레이트 잠금", isOn: vm.customBinding(\.lockSampleRate48k))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("키보드 · 렌더링 · 디버그 토글")
                            .font(.subheadline.bold())

                        Picker("수동 주사율 제한 (DXMT)", selection: vm.customBinding(\.targetRefreshRate)) {
                            Text("제한 없음 (권장 · Direct 허용)").tag(0)
                            Text("60 Hz (저발열 · 약수)").tag(60)
                            Text("120 Hz (Composited 주의)").tag(120)
                            Text("144 Hz (외장 144Hz 모니터용)").tag(144)
                            Text("240 Hz (외장 240Hz 모니터용)").tag(240)
                        }
                        .help("DXMT 프레임 페이싱을 켜면 macOS 하드웨어 직결(Direct)이 풀릴 수 있어, 평소엔 '제한 없음'을 두고 인게임 FPS(120 또는 240 fps)로 조절하는 것을 권장합니다.")

                        Toggle("영문(ABC) 입력기 잠금 & 키 길게 누르기 차단 (한글 채팅 시 해제)", isOn: vm.customBinding(\.lockASCIIInputSource))

                        Toggle("winemac.drv 키 입력 직결 패스트패스 (지연·타이머 병합 차단)", isOn: vm.customBinding(\.rawKeyFastpath))
                            .disabled(vm.config.engineTrack == .stockBaseline)
                            .help("일반 키와 좌·우 Shift를 NSApplication 메뉴 탐색 없이 직결하고, 게임 내부의 macOS App Nap과 타이머 병합을 해제합니다.")

                        Toggle("XDR/HDR 합성 우회 (dxgi.forceSDR)", isOn: vm.customBinding(\.forceSDR))

                        Toggle("초기 세팅 시 창모드(Windowed) 안전 고정 (화이트스크린 방지)", isOn: vm.customBinding(\.borderlessWindowed))
                            .help("Bottle 초기화 또는 'Bottle 레지스트리 재적용' 실행 시 안전한 창모드(Windowed)로 고정합니다. 평소 게임 실행 시에는 인게임 화면 설정을 덮어쓰지 않습니다.")

                        Toggle("Apple VideoToolbox 하드웨어 BGA 가속", isOn: vm.customBinding(\.hardwareBGADecoding))

                        Toggle("Steam 백그라운드 크로미움 경량화", isOn: vm.customBinding(\.lightweightSteamMode))

                        Toggle("게임 실행 시 다른 앱 창 숨기기 (WindowServer 부하 감소)", isOn: vm.directBinding(\.hideOtherAppsOnLaunch))
                            .help("실행 중인 다른 앱을 끄지 않고 창만 숨겨 WindowServer 화면 합성 부하를 줄입니다. Dock 클릭이나 Cmd+Tab으로 즉시 복구됩니다.")

                        Toggle("게임 중 방해 금지 모드 자동화 (Apple 단축어 연동)", isOn: vm.directBinding(\.autoFocusModeWithShortcuts))
                            .help("실제 게임 실행·종료에 맞춰 '\(InputOptimizer.focusOnShortcutName)' / '\(InputOptimizer.focusOffShortcutName)' 단축어를 호출합니다. Wine 창으로 전환돼도 집중 모드가 풀리지 않습니다.")

                        if vm.config.autoFocusModeWithShortcuts {
                            HStack(spacing: 8) {
                                Text("단축어 앱에 '\(InputOptimizer.focusOnShortcutName)' · '\(InputOptimizer.focusOffShortcutName)' 생성 필요")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Button("단축어 앱 열기") {
                                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Shortcuts.app"))
                                }
                                .buttonStyle(.link)
                                .font(.caption2)
                            }
                            .padding(.leading, 18)
                        }

                        Toggle("Metal Performance HUD 오버레이 표시 (FPS/프레임 타임 계측)", isOn: vm.directBinding(\.showMetalHUD))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                HStack {
                    Button("Bottle 레지스트리 재적용") {
                        vm.initializeBottleOnly()
                    }
                    .disabled(vm.isBusy || vm.isGameRunning)

                    Button("저장 경로 기본값 복원") {
                        vm.resetToInternalLibraryFolder()
                    }
                    .disabled(vm.isBusy || vm.isGameRunning)

                    Spacer()
                }

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(vm.consoleLogs.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(.caption2, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(8)
                }
                .frame(height: 110)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .padding(.top, 6)
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Bottom Launch Bar

    private var primaryLaunchBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("현재 활성 세팅: \(vm.config.playMode.title)")
                    .font(.caption.weight(.semibold))
                Text(vm.config.engineTrack == .stockBaseline
                    ? "오디오 순정 WASAPI · 화면 \(vm.config.targetRefreshRate > 0 ? "\(vm.config.targetRefreshRate)Hz" : "무제한") · 엔진 Baseline (\(vm.engineStatus?.baselineWineVersion ?? "Wine"))"
                    : "오디오 \(vm.config.latencyPreset.audioPeriodFrames) Samples · 화면 \(vm.config.targetRefreshRate > 0 ? "\(vm.config.targetRefreshRate)Hz" : "무제한") · 엔진 \(vm.engineStatus?.patchedWineAvailable == true ? "DJMAX Custom (CrossOver 26.3 + DXMT)" : (vm.engineStatus?.baselineWineVersion ?? "준비 중"))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Steam 열기 (다운로드 / 로그인)") {
                if vm.isSteamInstalled {
                    vm.launchGame(steamOnly: true)
                } else {
                    vm.setupBottleAndSteam()
                }
            }
            .disabled(vm.isBusy || vm.isGameRunning || !vm.isEngineReady)

            Button {
                if !vm.isEngineReady {
                    vm.installPrebuiltEngine()
                } else if vm.isSteamInstalled {
                    vm.launchGame(steamOnly: false)
                } else {
                    vm.setupBottleAndSteam()
                }
            } label: {
                Label(
                    !vm.isEngineReady ? (vm.isBusy ? "엔진 설치 중..." : "1단계: 저지연 엔진 설치") : (vm.isGameRunning ? "플레이 중 (저지연 부스터 ON)" : (vm.isSteamInstalled ? "DJMAX RESPECT V 실행" : "2단계: Steam 설치 및 시작")),
                    systemImage: !vm.isEngineReady ? "arrow.down.circle.fill" : "play.fill"
                )
                .font(.headline)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(vm.isBusy || vm.isGameRunning)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
    }
}
