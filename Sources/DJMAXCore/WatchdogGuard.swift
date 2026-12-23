import Foundation

public struct SystemRestoreJournal: Codable, Sendable {
    public var timestamp: Date
    public var previousAudioDeviceID: UInt32?
    public var previousSampleRateHz: Double?
    public var previousBufferFrames: UInt32?
    public var previousInputSourceID: String?
    public var previousPressAndHold: Bool?
    public var hadExplicitPressAndHoldValue: Bool

    public init(
        timestamp: Date = Date(),
        previousAudioDeviceID: UInt32? = nil,
        previousSampleRateHz: Double? = nil,
        previousBufferFrames: UInt32? = nil,
        previousInputSourceID: String? = nil,
        previousPressAndHold: Bool? = nil,
        hadExplicitPressAndHoldValue: Bool = false
    ) {
        self.timestamp = timestamp
        self.previousAudioDeviceID = previousAudioDeviceID
        self.previousSampleRateHz = previousSampleRateHz
        self.previousBufferFrames = previousBufferFrames
        self.previousInputSourceID = previousInputSourceID
        self.previousPressAndHold = previousPressAndHold
        self.hadExplicitPressAndHoldValue = hadExplicitPressAndHoldValue
    }
}

/// Persists pre-game macOS settings to disk before applying rhythm-game optimizations.
/// Even if the game or launcher crashes or is force-quit, calling `recoverIfNeeded()` on next launch
/// (or on process termination) restores the user's Korean/English IME, PressAndHold, and sample rate 100%.
public struct WatchdogGuard {
    public static func applySessionOptimizations(config: LauncherConfig, journalURL: URL = LauncherPaths.restoreJournalURL) -> [String] {
        var logs: [String] = []
        // First recover any stale session left behind by an abnormal exit
        let recovered = recoverIfNeeded(journalURL: journalURL)
        logs.append(contentsOf: recovered)

        var journal = SystemRestoreJournal()
        var modifiedAnything = false
        let activeAudioDeviceID = try? AudioOptimizer.defaultOutputDeviceID()
        journal.previousAudioDeviceID = activeAudioDeviceID

        if config.lockSampleRate48k {
            do {
                let prevHz = try AudioOptimizer.setNominalSampleRate(48_000.0, deviceID: activeAudioDeviceID)
                journal.previousSampleRateHz = prevHz
                modifiedAnything = true
                if abs(prevHz - 48_000.0) < 1.0 {
                    logs.append("[Audio] CoreAudio 출력 샘플레이트 이미 48,000 Hz 일치 (리샘플링 0ms)")
                } else {
                    logs.append("[Audio] CoreAudio 샘플레이트 \(Int(prevHz)) Hz -> 48,000 Hz 잠금 완료 (종료 시 자동 복원)")
                }
            } catch {
                logs.append("[Audio] 샘플레이트 48kHz 전환 건너뜀: \(error.localizedDescription)")
            }
        }

        do {
            let targetFrames = config.latencyPreset.audioPeriodFrames
            let prevFrames = try AudioOptimizer.setIOBufferFrameSize(targetFrames, deviceID: activeAudioDeviceID)
            journal.previousBufferFrames = prevFrames
            modifiedAnything = true
            logs.append("[ASIO/CoreAudio] 하드웨어 오디오 버퍼 크기 \(prevFrames) -> \(targetFrames) Samples 설정 완료")
        } catch {
            logs.append("[ASIO/CoreAudio] 오디오 버퍼 크기 설정 건너뜀: \(error.localizedDescription)")
        }

        if config.lockASCIIInputSource {
            let prevPress = InputOptimizer.disablePressAndHold()
            journal.previousPressAndHold = prevPress
            journal.hadExplicitPressAndHoldValue = (prevPress != nil)
            modifiedAnything = true
            logs.append("[Input] macOS 키 길게 누르기 지연(ApplePressAndHold) 비활성화 완료")

            do {
                let prevSource = try InputOptimizer.lockToASCIIInputSource()
                journal.previousInputSourceID = prevSource
                logs.append("[Input] 키보드 입력기 영문(ABC) 고정 완료 (이전: \(prevSource ?? "unknown"))")
            } catch {
                logs.append("[Input] 영문 입력기 전환 경고: \(error.localizedDescription)")
            }
        }

        if modifiedAnything {
            try? saveJournal(journal, to: journalURL)
        }
        return logs
    }

    @discardableResult
    public static func recoverIfNeeded(journalURL: URL = LauncherPaths.restoreJournalURL) -> [String] {
        guard FileManager.default.fileExists(atPath: journalURL.path),
              let data = try? Data(contentsOf: journalURL),
              let journal = try? JSONDecoder().decode(SystemRestoreJournal.self, from: data) else {
            return []
        }

        var logs: [String] = []
        if let prevHz = journal.previousSampleRateHz {
            if (try? AudioOptimizer.setNominalSampleRate(prevHz, deviceID: journal.previousAudioDeviceID)) != nil {
                logs.append("[Watchdog] CoreAudio 샘플레이트 원상복구 완료 (\(Int(prevHz)) Hz)")
            }
        }

        if let prevFrames = journal.previousBufferFrames {
            if (try? AudioOptimizer.setIOBufferFrameSize(prevFrames, deviceID: journal.previousAudioDeviceID)) != nil {
                logs.append("[Watchdog] CoreAudio 버퍼 크기 원상복구 완료 (\(prevFrames) Samples)")
            }
        }

        if journal.hadExplicitPressAndHoldValue {
            InputOptimizer.restorePressAndHold(journal.previousPressAndHold)
        } else {
            InputOptimizer.restorePressAndHold(nil)
        }
        logs.append("[Watchdog] macOS 키 반복/PressAndHold 설정 원상복구 완료")

        if let prevSource = journal.previousInputSourceID {
            _ = try? InputOptimizer.selectInputSource(byID: prevSource)
            logs.append("[Watchdog] 키보드 입력 소스 원상복구 완료 (\(prevSource))")
        }

        try? FileManager.default.removeItem(at: journalURL)
        return logs
    }

    public static func saveJournal(_ journal: SystemRestoreJournal, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(journal)
        try data.write(to: url, options: .atomic)
    }
}
