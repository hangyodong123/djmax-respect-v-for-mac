import Foundation
import AppKit

public struct HardwareProfile: Codable, Sendable, Equatable {
    public let chipName: String
    public let memoryGB: Int
    public let logicalCores: Int
    public let isProOrHigherChip: Bool
    public let displayName: String
    public let displayMaxRefreshHz: Int
    public let isLowPowerMode: Bool

    /// Short human-readable summary shown in the launcher header.
    public var summaryText: String {
        "\(chipName) · \(memoryGB)GB RAM · \(displayName) (\(displayMaxRefreshHz)Hz)"
    }

    /// Optimal target refresh rate snapped cleanly to the connected display's native capability.
    public var recommendedRefreshRate: Int {
        if displayMaxRefreshHz >= 140 {
            return displayMaxRefreshHz
        } else if displayMaxRefreshHz >= 118 {
            return 120
        } else {
            return 60
        }
    }
}

public struct HardwareDetector {
    @MainActor
    public static func detectCurrentMac() -> HardwareProfile {
        let chip = querySysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        let memBytes = ProcessInfo.processInfo.physicalMemory
        let memGB = Int((Double(memBytes) / (1024.0 * 1024.0 * 1024.0)).rounded())
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

        let upperChip = chip.uppercased()
        let isProOrHigher = upperChip.contains("PRO")
            || upperChip.contains("MAX")
            || upperChip.contains("ULTRA")
            || memGB >= 24

        let screen = NSScreen.main ?? NSScreen.screens.first
        let maxFPS = max(screen?.maximumFramesPerSecond ?? 60, 60)
        let screenName = screen?.localizedName ?? "내장 디스플레이"

        return HardwareProfile(
            chipName: chip,
            memoryGB: memGB,
            logicalCores: cores,
            isProOrHigherChip: isProOrHigher,
            displayName: screenName,
            displayMaxRefreshHz: maxFPS,
            isLowPowerMode: lowPower
        )
    }

    /// Headless / CLI-safe detection when NSApplication main screen isn't active.
    public static func detectHeadless() -> HardwareProfile {
        let chip = querySysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        let memBytes = ProcessInfo.processInfo.physicalMemory
        let memGB = Int((Double(memBytes) / (1024.0 * 1024.0 * 1024.0)).rounded())
        let cores = ProcessInfo.processInfo.activeProcessorCount
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let upperChip = chip.uppercased()
        let isProOrHigher = upperChip.contains("PRO")
            || upperChip.contains("MAX")
            || upperChip.contains("ULTRA")
            || memGB >= 24

        return HardwareProfile(
            chipName: chip,
            memoryGB: memGB,
            logicalCores: cores,
            isProOrHigherChip: isProOrHigher,
            displayName: isProOrHigher ? "ProMotion 디스플레이" : "내장 디스플레이",
            displayMaxRefreshHz: isProOrHigher ? 120 : 60,
            isLowPowerMode: lowPower
        )
    }

    private static func querySysctlString(_ name: String) -> String? {
        var size: Int = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
            return nil
        }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else {
            return nil
        }
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
