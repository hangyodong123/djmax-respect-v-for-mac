import Foundation
import Carbon
import Darwin

public struct InputSourceSnapshot: Codable, Sendable, Equatable {
    public let previousInputSourceID: String?
    public let previousPressAndHoldEnabled: Bool?
}

public enum InputOptimizerError: LocalizedError {
    case asciiInputSourceNotFound
    case selectionFailed(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .asciiInputSourceNotFound:
            return "영문(ABC/ASCII) 키보드 입력 소스를 찾을 수 없습니다."
        case .selectionFailed(let status):
            return "영문 입력 소스 전환 실패 (OSStatus: \(status))"
        }
    }
}

/// Optimizes macOS keyboard pipeline for multi-key rhythm gameplay:
/// 1. Locks active keyboard layout to ASCII (`com.apple.keylayout.ABC` / `US`) so Korean IME composition never intercepts rapid notes.
/// 2. Disables macOS `ApplePressAndHoldEnabled` accent popup delay so long-notes (LN) and rapid trills register immediately.
/// 3. Disables App Nap & elevates launcher/watchdog scheduling priority (`QoS: userInteractive`).
public struct InputOptimizer {
    public static func currentInputSourceID() -> String? {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(current, kTISPropertyInputSourceID) else {
            return nil
        }
        let cfStr = Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue()
        return cfStr as String
    }

    /// Returns true if the active macOS keyboard layout is an ASCII-capable non-IME layout (e.g. ABC / US).
    public static func isCurrentInputSourceASCII() -> Bool {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let catPtr = TISGetInputSourceProperty(current, kTISPropertyInputSourceCategory),
              let asciiPtr = TISGetInputSourceProperty(current, kTISPropertyInputSourceIsASCIICapable) else {
            return false
        }
        let category = Unmanaged<CFString>.fromOpaque(catPtr).takeUnretainedValue() as String
        let isASCII = CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(asciiPtr).takeUnretainedValue())
        // Keyboard layouts have category kTISCategoryKeyboardInputSource and type kTISTypeKeyboardLayout (not input mode)
        if let typePtr = TISGetInputSourceProperty(current, kTISPropertyInputSourceType) {
            let sourceType = Unmanaged<CFString>.fromOpaque(typePtr).takeUnretainedValue() as String
            if sourceType != (kTISTypeKeyboardLayout as String) {
                return false
            }
        }
        return category == (kTISCategoryKeyboardInputSource as String) && isASCII
    }

    /// Inspects macOS Accessibility keyboard settings (Sticky Keys / Slow Keys) that can interfere with
    /// rapid Side Track (Left/Right Shift) taps and simultaneous chords in rhythm gameplay.
    public static func detectAccessibilityKeyInterference() -> (stickyKeys: Bool, slowKeys: Bool) {
        let domain = "com.apple.universalaccess" as CFString
        let sticky = (CFPreferencesCopyAppValue("stickyKey" as CFString, domain) as? NSNumber)?.boolValue ?? false
        let slow = (CFPreferencesCopyAppValue("slowKey" as CFString, domain) as? NSNumber)?.boolValue ?? false
        return (sticky, slow)
    }

    /// Switches macOS active keyboard input source to ASCII/ABC and returns the previous source ID for automatic restoration.
    @discardableResult
    public static func lockToASCIIInputSource() throws -> String? {
        let previousID = currentInputSourceID()

        let preferredIDs = [
            "com.apple.keylayout.ABC",
            "com.apple.keylayout.US",
            "com.apple.keylayout.USInternational-PC"
        ]

        for candidateID in preferredIDs {
            if try selectInputSource(byID: candidateID) {
                return previousID
            }
        }

        // Fallback: any ASCII-capable keyboard layout installed on the system
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource!,
            kTISPropertyInputSourceIsASCIICapable: kCFBooleanTrue!,
            kTISPropertyInputSourceIsSelectCapable: kCFBooleanTrue!
        ]
        if let list = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource],
           let first = list.first {
            let status = TISSelectInputSource(first)
            if status == noErr {
                return previousID
            }
            throw InputOptimizerError.selectionFailed(status)
        }

        throw InputOptimizerError.asciiInputSourceNotFound
    }

    @discardableResult
    public static func selectInputSource(byID sourceID: String) throws -> Bool {
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceID: sourceID as CFString
        ]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource],
              let target = list.first else {
            return false
        }
        let status = TISSelectInputSource(target)
        if status != noErr {
            throw InputOptimizerError.selectionFailed(status)
        }
        return true
    }

    /// Reads current global `ApplePressAndHoldEnabled` value and disables it during gameplay.
    public static func disablePressAndHold() -> Bool? {
        let defaults = UserDefaults.standard
        let globalDomain = defaults.persistentDomain(forName: UserDefaults.globalDomain)
        let previous = globalDomain?["ApplePressAndHoldEnabled"] as? Bool

        CFPreferencesSetValue(
            "ApplePressAndHoldEnabled" as CFString,
            kCFBooleanFalse,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
        return previous
    }

    public static func restorePressAndHold(_ previous: Bool?) {
        let value: CFPropertyList? = previous.map { $0 ? kCFBooleanTrue : kCFBooleanFalse }
        CFPreferencesSetValue(
            "ApplePressAndHoldEnabled" as CFString,
            value,
            kCFPreferencesAnyApplication,
            kCFPreferencesCurrentUser,
            kCFPreferencesAnyHost
        )
        CFPreferencesAppSynchronize(kCFPreferencesAnyApplication)
    }

    /// Acquires a macOS latency-critical activity token disabling App Nap and elevating QoS to UserInteractive.
    public static func beginLatencyCriticalActivity(reason: String = "DJMAX RESPECT V Low-Latency Rhythm Session") -> NSObjectProtocol {
        ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .latencyCritical],
            reason: reason
        )
    }

    public static func endLatencyCriticalActivity(_ token: NSObjectProtocol) {
        ProcessInfo.processInfo.endActivity(token)
    }

    // MARK: - Official Apple Shortcuts Focus Mode Integration

    public static let focusOnShortcutName = "DJMAX 방해금지 켜기"
    public static let focusOffShortcutName = "DJMAX 방해금지 끄기"

    /// Queries `/usr/bin/shortcuts list` to check whether the user created the two Focus shortcuts.
    public static func focusShortcutAvailability() -> (hasOn: Bool, hasOff: Bool) {
        let cli = URL(fileURLWithPath: "/usr/bin/shortcuts")
        guard FileManager.default.isExecutableFile(atPath: cli.path) else {
            return (false, false)
        }
        let proc = Process()
        proc.executableURL = cli
        proc.arguments = ["list"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return (false, false) }
            let names = Set(
                (String(data: data, encoding: .utf8) ?? "")
                    .split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
            )
            return (names.contains(focusOnShortcutName), names.contains(focusOffShortcutName))
        } catch {
            return (false, false)
        }
    }

    /// Runs `/usr/bin/shortcuts run <name>` via `posix_spawn` using exact UTF-8 NFC bytes.
    /// IMPORTANT: `Foundation.Process` converts every argument via `NSString.fileSystemRepresentation` (HFS+ NFD),
    /// which decomposes Hangul jamo and causes Apple's `BackgroundShortcutRunner` to fail with
    /// "단축어를 찾을 수 없음" (`exit 1`)! Using `posix_spawn` with NFC preserves exact Hangul bytes.
    private static func spawnShortcutsRunNFC(name: String) -> Int32 {
        let cliPath = "/usr/bin/shortcuts"
        let nfcName = name.precomposedStringWithCanonicalMapping
        var fileActions: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&fileActions)
        defer { posix_spawn_file_actions_destroy(&fileActions) }
        posix_spawn_file_actions_addopen(&fileActions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&fileActions, STDERR_FILENO, "/dev/null", O_WRONLY, 0)

        let argvStrings = [cliPath, "run", nfcName]
        var cArgs: [UnsafeMutablePointer<CChar>?] = argvStrings.map { strdup($0) }
        cArgs.append(nil)
        defer {
            for ptr in cArgs where ptr != nil { free(ptr) }
        }

        var pid: pid_t = 0
        let spawnErr = posix_spawn(&pid, cliPath, &fileActions, nil, &cArgs, environ)
        guard spawnErr == 0 else {
            return -spawnErr
        }

        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
        if (status & 0x7f) == 0 {
            return (status >> 8) & 0xff
        }
        return -1
    }

    /// Runs the official macOS Shortcuts CLI to enable or disable Do Not Disturb during gameplay.
    /// Gracefully skips without throwing if the user has not created the shortcut yet.
    @discardableResult
    public static func runFocusShortcut(enable: Bool) -> (ran: Bool, log: String) {
        let targetName = enable ? focusOnShortcutName : focusOffShortcutName
        let availability = focusShortcutAvailability()
        let exists = enable ? availability.hasOn : availability.hasOff
        guard exists else {
            return (
                false,
                "[Focus] 단축어 '\(targetName)' 미등록으로 건너뜀 (단축어 앱에서 1줄 액션 생성 시 자동 동작)"
            )
        }

        let code = spawnShortcutsRunNFC(name: targetName)
        if code == 0 {
            return (
                true,
                enable
                    ? "[Focus] 단축어 '\(targetName)' 실행 완료 (게임 중 알림 배너 차단)"
                    : "[Focus] 단축어 '\(targetName)' 실행 완료 (방해 금지 모드 해제)"
            )
        }
        return (false, "[Focus] 단축어 '\(targetName)' 실행 실패 (코드 \(code))")
    }
}
