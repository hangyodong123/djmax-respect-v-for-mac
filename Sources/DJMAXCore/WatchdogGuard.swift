import Foundation

public struct AudioDeviceRestoreEntry: Codable, Sendable, Equatable {
    public var deviceID: UInt32
    public var previousSampleRateHz: Double?
    public var previousBufferFrames: UInt32?

    public init(deviceID: UInt32, previousSampleRateHz: Double? = nil, previousBufferFrames: UInt32? = nil) {
        self.deviceID = deviceID
        self.previousSampleRateHz = previousSampleRateHz
        self.previousBufferFrames = previousBufferFrames
    }
}

public struct SystemRestoreJournal: Codable, Sendable {
    public var timestamp: Date
    public var previousAudioDeviceID: UInt32?
    public var previousSampleRateHz: Double?
    public var previousBufferFrames: UInt32?
    public var audioDevices: [AudioDeviceRestoreEntry]?
    public var previousInputSourceID: String?
    public var previousPressAndHold: Bool?
    public var hadExplicitPressAndHoldValue: Bool
    public var modifiedPressAndHold: Bool?
    public var enabledFocusShortcut: Bool?

    public init(
        timestamp: Date = Date(),
        previousAudioDeviceID: UInt32? = nil,
        previousSampleRateHz: Double? = nil,
        previousBufferFrames: UInt32? = nil,
        audioDevices: [AudioDeviceRestoreEntry]? = nil,
        previousInputSourceID: String? = nil,
        previousPressAndHold: Bool? = nil,
        hadExplicitPressAndHoldValue: Bool = false,
        modifiedPressAndHold: Bool? = nil,
        enabledFocusShortcut: Bool? = nil
    ) {
        self.timestamp = timestamp
        self.previousAudioDeviceID = previousAudioDeviceID
        self.previousSampleRateHz = previousSampleRateHz
        self.previousBufferFrames = previousBufferFrames
        self.audioDevices = audioDevices
        self.previousInputSourceID = previousInputSourceID
        self.previousPressAndHold = previousPressAndHold
        self.hadExplicitPressAndHoldValue = hadExplicitPressAndHoldValue
        self.modifiedPressAndHold = modifiedPressAndHold
        self.enabledFocusShortcut = enabledFocusShortcut
    }
}

/// Persists pre-game macOS settings to disk before applying rhythm-game optimizations.
/// Even if the game or launcher crashes or is force-quit, calling `recoverIfNeeded()` on next launch
/// (or on process termination) restores the user's Korean/English IME, PressAndHold, and per-device sample rates 100%.
public struct WatchdogGuard {
    private static let journalLock = NSLock()

    public static func applySessionOptimizations(config: LauncherConfig, journalURL: URL = LauncherPaths.restoreJournalURL) -> [String] {
        journalLock.lock()
        defer { journalLock.unlock() }

        var logs: [String] = []
        // First recover any stale session left behind by an abnormal exit
        let recovered = recoverIfNeededUnlocked(journalURL: journalURL)
        logs.append(contentsOf: recovered)

        var journal = SystemRestoreJournal()
        var modifiedAnything = false
        let activeAudioDeviceID = try? AudioOptimizer.defaultOutputDeviceID()
        journal.previousAudioDeviceID = activeAudioDeviceID
        var deviceEntry = activeAudioDeviceID.map { AudioDeviceRestoreEntry(deviceID: $0) }

        if config.lockSampleRate48k {
            do {
                let prevHz = try AudioOptimizer.setNominalSampleRate(48_000.0, deviceID: activeAudioDeviceID)
                journal.previousSampleRateHz = prevHz
                deviceEntry?.previousSampleRateHz = prevHz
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
            deviceEntry?.previousBufferFrames = prevFrames
            modifiedAnything = true
            logs.append("[ASIO/CoreAudio] 하드웨어 오디오 버퍼 크기 \(prevFrames) -> \(targetFrames) Samples 설정 완료")
        } catch {
            logs.append("[ASIO/CoreAudio] 오디오 버퍼 크기 설정 건너뜀: \(error.localizedDescription)")
        }

        if let entry = deviceEntry, entry.previousSampleRateHz != nil || entry.previousBufferFrames != nil {
            journal.audioDevices = [entry]
        }

        journal.modifiedPressAndHold = false
        if config.lockASCIIInputSource {
            let prevPress = InputOptimizer.disablePressAndHold()
            journal.previousPressAndHold = prevPress
            journal.hadExplicitPressAndHoldValue = (prevPress != nil)
            journal.modifiedPressAndHold = true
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

        if config.autoFocusModeWithShortcuts {
            let result = InputOptimizer.runFocusShortcut(enable: true)
            logs.append(result.log)
            if result.ran {
                journal.enabledFocusShortcut = true
                modifiedAnything = true
            }
        }

        if modifiedAnything {
            try? saveJournal(journal, to: journalURL)
        }
        return logs
    }

    /// Records the pre-modification sample rate & buffer of an audio device hot-plugged mid-session
    /// (e.g. plugging in wired earphones or a USB DAC) and applies 48kHz lock so exit recovery restores every device touched.
    @discardableResult
    public static func recordAndOptimizeHotPluggedAudioDevice(
        config: LauncherConfig,
        journalURL: URL = LauncherPaths.restoreJournalURL
    ) -> [String] {
        journalLock.lock()
        defer { journalLock.unlock() }

        guard let deviceID = try? AudioOptimizer.defaultOutputDeviceID() else { return [] }
        guard FileManager.default.fileExists(atPath: journalURL.path),
              let data = try? Data(contentsOf: journalURL),
              var journal = try? JSONDecoder().decode(SystemRestoreJournal.self, from: data) else {
            return []
        }

        var devices = journal.audioDevices ?? []
        if devices.isEmpty, let initialID = journal.previousAudioDeviceID {
            devices.append(AudioDeviceRestoreEntry(
                deviceID: initialID,
                previousSampleRateHz: journal.previousSampleRateHz,
                previousBufferFrames: journal.previousBufferFrames
            ))
        }
        // Already recorded this device earlier in the same session
        if devices.contains(where: { $0.deviceID == deviceID }) {
            return []
        }

        var logs: [String] = []
        var entry = AudioDeviceRestoreEntry(deviceID: deviceID)
        if config.lockSampleRate48k,
           let prevHz = try? AudioOptimizer.setNominalSampleRate(48_000.0, deviceID: deviceID) {
            entry.previousSampleRateHz = prevHz
            if abs(prevHz - 48_000.0) >= 1.0 {
                logs.append("[Audio 핫플러그] 새 출력 장치 샘플레이트 \(Int(prevHz)) Hz -> 48,000 Hz 잠금 (종료 시 개별 복원)")
            }
        }
        let targetFrames = config.latencyPreset.audioPeriodFrames
        if let prevFrames = try? AudioOptimizer.setIOBufferFrameSize(targetFrames, deviceID: deviceID) {
            entry.previousBufferFrames = prevFrames
        }
        if entry.previousSampleRateHz != nil || entry.previousBufferFrames != nil {
            devices.append(entry)
            journal.audioDevices = devices
            try? saveJournal(journal, to: journalURL)
        }
        return logs
    }

    @discardableResult
    public static func recoverIfNeeded(journalURL: URL = LauncherPaths.restoreJournalURL) -> [String] {
        journalLock.lock()
        defer { journalLock.unlock() }
        return recoverIfNeededUnlocked(journalURL: journalURL)
    }

    private static func recoverIfNeededUnlocked(journalURL: URL) -> [String] {
        guard FileManager.default.fileExists(atPath: journalURL.path),
              let data = try? Data(contentsOf: journalURL),
              let journal = try? JSONDecoder().decode(SystemRestoreJournal.self, from: data) else {
            return []
        }

        var logs: [String] = []
        var remainingAudioDevices: [AudioDeviceRestoreEntry] = []
        var remainingLegacySampleRateHz: Double?
        var remainingLegacyBufferFrames: UInt32?
        var remainingInputSourceID: String?
        var remainingFocusShortcut: Bool?

        if let devices = journal.audioDevices, !devices.isEmpty {
            for entry in devices {
                var failedHz: Double?
                var failedFrames: UInt32?
                if let prevHz = entry.previousSampleRateHz {
                    if (try? AudioOptimizer.setNominalSampleRate(prevHz, deviceID: entry.deviceID)) != nil {
                        logs.append("[Watchdog] CoreAudio 장치(\(entry.deviceID)) 샘플레이트 원상복구 완료 (\(Int(prevHz)) Hz)")
                    } else {
                        failedHz = prevHz
                        logs.append("[Watchdog 경고] CoreAudio 장치(\(entry.deviceID)) 샘플레이트 원상복구 실패 (\(Int(prevHz)) Hz)")
                    }
                }
                if let prevFrames = entry.previousBufferFrames {
                    if (try? AudioOptimizer.setIOBufferFrameSize(prevFrames, deviceID: entry.deviceID)) != nil {
                        logs.append("[Watchdog] CoreAudio 장치(\(entry.deviceID)) 버퍼 크기 원상복구 완료 (\(prevFrames) Samples)")
                    } else {
                        failedFrames = prevFrames
                        logs.append("[Watchdog 경고] CoreAudio 장치(\(entry.deviceID)) 버퍼 크기 원상복구 실패 (\(prevFrames) Samples)")
                    }
                }
                if failedHz != nil || failedFrames != nil {
                    remainingAudioDevices.append(AudioDeviceRestoreEntry(
                        deviceID: entry.deviceID,
                        previousSampleRateHz: failedHz,
                        previousBufferFrames: failedFrames
                    ))
                }
            }
        } else {
            if let prevHz = journal.previousSampleRateHz {
                if (try? AudioOptimizer.setNominalSampleRate(prevHz, deviceID: journal.previousAudioDeviceID)) != nil {
                    logs.append("[Watchdog] CoreAudio 샘플레이트 원상복구 완료 (\(Int(prevHz)) Hz)")
                } else {
                    remainingLegacySampleRateHz = prevHz
                    logs.append("[Watchdog 경고] CoreAudio 샘플레이트 원상복구 실패 (\(Int(prevHz)) Hz)")
                }
            }
            if let prevFrames = journal.previousBufferFrames {
                if (try? AudioOptimizer.setIOBufferFrameSize(prevFrames, deviceID: journal.previousAudioDeviceID)) != nil {
                    logs.append("[Watchdog] CoreAudio 버퍼 크기 원상복구 완료 (\(prevFrames) Samples)")
                } else {
                    remainingLegacyBufferFrames = prevFrames
                    logs.append("[Watchdog 경고] CoreAudio 버퍼 크기 원상복구 실패 (\(prevFrames) Samples)")
                }
            }
        }

        let shouldRestorePressAndHold = journal.modifiedPressAndHold
            ?? (journal.hadExplicitPressAndHoldValue || journal.previousInputSourceID != nil)
        if shouldRestorePressAndHold {
            if journal.hadExplicitPressAndHoldValue {
                InputOptimizer.restorePressAndHold(journal.previousPressAndHold)
            } else {
                InputOptimizer.restorePressAndHold(nil)
            }
            logs.append("[Watchdog] macOS 키 반복/PressAndHold 설정 원상복구 완료")
        }

        if let prevSource = journal.previousInputSourceID {
            do {
                let restored = try InputOptimizer.selectInputSource(byID: prevSource)
                if restored {
                    logs.append("[Watchdog] 키보드 입력 소스 원상복구 완료 (\(prevSource))")
                } else {
                    remainingInputSourceID = prevSource
                    logs.append("[Watchdog 경고] 키보드 입력 소스 원상복구 실패: 대상을 찾을 수 없음 (\(prevSource))")
                }
            } catch {
                remainingInputSourceID = prevSource
                logs.append("[Watchdog 경고] 키보드 입력 소스 원상복구 실패 (\(prevSource)): \(error.localizedDescription)")
            }
        }

        if journal.enabledFocusShortcut == true {
            let result = InputOptimizer.runFocusShortcut(enable: false)
            logs.append(result.log)
            if !result.ran {
                remainingFocusShortcut = true
            }
        }

        let hasRemainingFailures = !remainingAudioDevices.isEmpty
            || remainingLegacySampleRateHz != nil
            || remainingLegacyBufferFrames != nil
            || remainingInputSourceID != nil
            || remainingFocusShortcut == true

        if hasRemainingFailures {
            let remainingJournal = SystemRestoreJournal(
                timestamp: journal.timestamp,
                previousAudioDeviceID: (remainingLegacySampleRateHz != nil || remainingLegacyBufferFrames != nil) ? journal.previousAudioDeviceID : nil,
                previousSampleRateHz: remainingLegacySampleRateHz,
                previousBufferFrames: remainingLegacyBufferFrames,
                audioDevices: remainingAudioDevices.isEmpty ? nil : remainingAudioDevices,
                previousInputSourceID: remainingInputSourceID,
                previousPressAndHold: nil,
                hadExplicitPressAndHoldValue: false,
                modifiedPressAndHold: false,
                enabledFocusShortcut: remainingFocusShortcut
            )
            try? saveJournal(remainingJournal, to: journalURL)
        } else {
            try? FileManager.default.removeItem(at: journalURL)
        }
        return logs
    }

    public static func saveJournal(_ journal: SystemRestoreJournal, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(journal)
        try data.write(to: url, options: .atomic)
    }
}
