import SwiftUI
import AppKit
import DJMAXCore

@MainActor
final class LauncherViewModel: ObservableObject {
    @Published var config: LauncherConfig
    @Published var engineStatus: EngineStatus?
    @Published var audioTelemetry: AudioDeviceTelemetry?
    @Published var volumes: [StorageVolumeInfo] = []
    @Published var isBusy: Bool = false
    @Published var isGameRunning: Bool = false
    @Published var consoleLogs: [String] = []
    private var activeActivityToken: NSObjectProtocol?

    init() {
        self.config = LauncherPaths.loadConfig()
        appendLog("DJMAX Mac Launcher 준비 완료. 시스템 상태를 점검합니다...")
        refreshTelemetry()
    }

    func saveConfig() {
        do {
            try LauncherPaths.saveConfig(config)
        } catch {
            appendLog("[오류] 설정 저장 실패: \(error.localizedDescription)")
        }
    }

    func refreshTelemetry() {
        audioTelemetry = try? AudioOptimizer.probeDefaultOutputDevice()
        volumes = BottleManager.detectStorageVolumes()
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
            refreshTelemetry()
            appendLog("[Storage] Steam 게임 데이터 경로 변경: \(target.path)")
        }
    }

    func resetToInternalLibraryFolder() {
        config.steamLibraryPath = LauncherPaths.defaultSteamLibraryURL.path
        saveConfig()
        refreshTelemetry()
        appendLog("[Storage] 기본 내장 Bottle 경로로 되돌렸습니다.")
    }

    func initializeBottle() {
        guard !isBusy else { return }
        saveConfig()
        isBusy = true
        let snapshot = config
        appendLog("전용 Bottle 프로비저닝 및 DXMT · ASIO · 창모드 레지스트리 주입 시작...")

        Task.detached {
            do {
                let logs = try BottleManager.provisionBottle(config: snapshot)
                await MainActor.run {
                    logs.forEach { self.appendLog($0) }
                    self.appendLog("Bottle 준비 완료! (Wi-Fi 환경에서 'Steam 설치' 후 디제이맥스를 다운로드하세요)")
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

    func installSteam() {
        guard !isBusy else { return }
        saveConfig()
        isBusy = true
        let snapshot = config
        appendLog("정품 Windows Steam 클라이언트 다운로드 및 설치 시작...")

        Task {
            do {
                let logs = try await BottleManager.downloadAndInstallSteam(config: snapshot)
                logs.forEach { appendLog($0) }
            } catch {
                appendLog("[오류] \(error.localizedDescription)")
            }
            isBusy = false
            refreshTelemetry()
        }
    }

    func launchGame(steamOnly: Bool) {
        guard !isBusy && !isGameRunning else { return }
        saveConfig()
        isGameRunning = true
        let snapshot = config

        let optLogs = WatchdogGuard.applySessionOptimizations(config: snapshot)
        optLogs.forEach { appendLog($0) }
        refreshTelemetry()

        activeActivityToken = InputOptimizer.beginLatencyCriticalActivity()
        do {
            let proc = try BottleManager.launchDJMAX(config: snapshot, launchSteamOnly: steamOnly)
            appendLog(steamOnly ? "[Steam] 경량 모드로 Steam 실행됨 (PID \(proc.processIdentifier))" : "[DJMAX] 저지연 모드로 DJMAX RESPECT V 실행됨 (PID \(proc.processIdentifier))")

            proc.terminationHandler = { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    let restoreLogs = WatchdogGuard.recoverIfNeeded()
                    restoreLogs.forEach { self.appendLog($0) }
                    if let token = self.activeActivityToken {
                        InputOptimizer.endLatencyCriticalActivity(token)
                        self.activeActivityToken = nil
                    }
                    self.isGameRunning = false
                    self.refreshTelemetry()
                    self.appendLog("[세션 종료] 모든 macOS 오디오·입력기 설정이 안전하게 원복되었습니다.")
                }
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
                VStack(alignment: .leading, spacing: 16) {
                    telemetryBanner
                    HStack(alignment: .top, spacing: 16) {
                        audioAndASIOCard
                        displayAndThermalCard
                    }
                    storageCard
                    consoleCard
                }
                .padding(20)
            }

            Divider()
            bottomActionBar
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text("DJMAX Mac Launcher")
                        .font(.title2.bold())
                    Text("Open-Source Rhythm Engine")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.15))
                        .clipShape(Capsule())
                }
                Text("Apple Silicon 전용 초저지연(MacCoreASIO + DXMT 120Hz) 및 저발열 최적화 구동기")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                vm.refreshTelemetry()
            } label: {
                Label("상태 새로고침", systemImage: "arrow.clockwise")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var telemetryBanner: some View {
        HStack(spacing: 14) {
            statusPill(
                title: "구동 엔진",
                value: vm.engineStatus?.baselineWineVersion ?? "점검 중...",
                ok: vm.engineStatus?.baselineWineAvailable == true
            )
            statusPill(
                title: "Metal 그래픽 (DXMT)",
                value: vm.engineStatus?.dxmtVersion ?? (vm.engineStatus?.dxmtAvailable == true ? "활성" : "대기 중"),
                ok: vm.engineStatus?.dxmtAvailable == true
            )
            if let audio = vm.audioTelemetry {
                statusPill(
                    title: "CoreAudio 하드웨어 지연",
                    value: String(format: "%.2f ms (%dHz / %df)", audio.totalEstimatedLatencyMs, Int(audio.sampleRateHz), audio.bufferFrameSize),
                    ok: !audio.isBluetooth
                )
            }
        }
    }

    private func statusPill(title: String, value: String, ok: Bool) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(ok ? Color.green : Color.orange)
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.callout.monospacedDigit().weight(.semibold))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var audioAndASIOCard: some View {
        GroupBox("1. 사운드 & ASIO 초저지연 세팅") {
            VStack(alignment: .leading, spacing: 12) {
                Picker("오디오 백엔드", selection: $vm.config.audioBackend) {
                    ForEach(AudioBackendMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .onChange(of: vm.config.audioBackend) { _, _ in vm.saveConfig() }

                Picker("버퍼 크기 (Samples)", selection: $vm.config.latencyPreset) {
                    ForEach(LatencyPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .onChange(of: vm.config.latencyPreset) { _, _ in vm.saveConfig() }

                Text(vm.config.latencyPreset.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("48,000 Hz 원음 샘플레이트 잠금 (리샘플링 지연 0ms)", isOn: $vm.config.lockSampleRate48k)
                    .onChange(of: vm.config.lockSampleRate48k) { _, _ in vm.saveConfig() }

                if let audio = vm.audioTelemetry, audio.isBluetooth {
                    Text("⚠️ 블루투스 오디오가 감지되었습니다. 리듬게임 싱크를 위해 내장 스피커 또는 유선 이어폰/DAC 연결을 권장합니다.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var displayAndThermalCard: some View {
        GroupBox("2. 키보드 · 화면 지연 & 발열 억제") {
            VStack(alignment: .leading, spacing: 10) {
                Picker("주사율 페이싱 (DXMT)", selection: $vm.config.targetRefreshRate) {
                    Text("120 Hz (MacBook ProMotion 저큐 직결 · 권장)").tag(120)
                    Text("144 Hz (고주사율 외장 모니터)").tag(144)
                    Text("60 Hz (저발열 / 배터리 절약)").tag(60)
                    Text("제한 없음 (비권장 · 발열 증가)").tag(0)
                }
                .onChange(of: vm.config.targetRefreshRate) { _, _ in vm.saveConfig() }

                Toggle("영문(ABC) 입력기 고정 & 키 길게 누르기 지연 차단", isOn: $vm.config.lockASCIIInputSource)
                    .onChange(of: vm.config.lockASCIIInputSource) { _, _ in vm.saveConfig() }

                Toggle("XDR/HDR 합성 우회 (dxgi.forceSDR · 1프레임 단축)", isOn: $vm.config.forceSDR)
                    .onChange(of: vm.config.forceSDR) { _, _ in vm.saveConfig() }

                Toggle("테두리 없는 창모드 고정 (화이트스크린 방지)", isOn: $vm.config.borderlessWindowed)
                    .onChange(of: vm.config.borderlessWindowed) { _, _ in vm.saveConfig() }

                Toggle("BGA 하드웨어 가속 (Apple VideoToolbox <1W 저발열)", isOn: $vm.config.hardwareBGADecoding)
                    .onChange(of: vm.config.hardwareBGADecoding) { _, _ in vm.saveConfig() }

                Toggle("Steam 백그라운드 크로미움 경량화 (램/발열 절약)", isOn: $vm.config.lightweightSteamMode)
                    .onChange(of: vm.config.lightweightSteamMode) { _, _ in vm.saveConfig() }

                Toggle("Metal Performance HUD 표시 (FPS / 프레임 간격 실측)", isOn: $vm.config.showMetalHUD)
                    .onChange(of: vm.config.showMetalHUD) { _, _ in vm.saveConfig() }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var storageCard: some View {
        GroupBox("3. 게임 설치 경로 (내장 / 외장 SSD 지원 · 권장 여유 공간 120 GiB)") {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("현재 지정된 Steam 게임 라이브러리 경로:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(vm.config.steamLibraryPath)
                            .font(.callout.monospaced())
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button("외장 SSD / 다른 폴더 선택...") {
                        vm.chooseExternalLibraryFolder()
                    }
                    Button("내장 기본값") {
                        vm.resetToInternalLibraryFolder()
                    }
                }

                let availGiB = BottleManager.queryAvailableGiB(at: vm.config.steamLibraryPath)
                HStack(spacing: 8) {
                    Image(systemName: availGiB >= 115 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(availGiB >= 115 ? .green : .orange)
                    Text(String(format: "선택된 볼륨 여유 공간: %.1f GiB %@",
                                availGiB,
                                availGiB >= 115 ? "(디제이맥스 설치 가능)" : "(디제이맥스 본편 ~80GB + 패치 여유분 120GB 대비 부족 — 외장 SSD 선택 또는 용량 정리 필요)"))
                        .font(.caption)
                }
            }
            .padding(8)
        }
    }

    private var consoleCard: some View {
        GroupBox("실행 및 진단 로그") {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(vm.consoleLogs.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(8)
            }
            .frame(height: 120)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            Picker("엔진 트랙", selection: $vm.config.engineTrack) {
                ForEach(EngineTrack.allCases) { track in
                    Text(track.displayName).tag(track)
                }
            }
            .frame(width: 310)
            .onChange(of: vm.config.engineTrack) { _, _ in vm.saveConfig() }

            Spacer()

            Button("1. Bottle 초기화 / 최적화 주입") {
                vm.initializeBottle()
            }
            .disabled(vm.isBusy || vm.isGameRunning)

            Button("2. Steam 설치 (Wi-Fi)") {
                vm.installSteam()
            }
            .disabled(vm.isBusy || vm.isGameRunning)

            Button("Steam 열기") {
                vm.launchGame(steamOnly: true)
            }
            .disabled(vm.isBusy || vm.isGameRunning)

            Button {
                vm.launchGame(steamOnly: false)
            } label: {
                Label(vm.isGameRunning ? "플레이 중 (부스터 활성)" : "DJMAX RESPECT V 실행", systemImage: "play.fill")
                    .font(.headline)
                    .padding(.horizontal, 10)
            }
            .buttonStyle(.borderedProminent)
            .disabled(vm.isBusy || vm.isGameRunning)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}
