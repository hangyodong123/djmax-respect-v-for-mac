import Foundation
import CoreAudio
import AudioToolbox

public struct AudioDeviceTelemetry: Codable, Sendable, Equatable {
    public let deviceID: UInt32
    public let deviceName: String
    public let transportType: String
    public let isBluetooth: Bool
    public let sampleRateHz: Double
    public let bufferFrameSize: UInt32
    public let minBufferFrameSize: UInt32
    public let maxBufferFrameSize: UInt32
    public let deviceLatencyFrames: UInt32
    public let streamLatencyFrames: UInt32
    public let safetyOffsetFrames: UInt32

    /// Total estimated hardware + CoreAudio output buffer latency in milliseconds.
    public var totalEstimatedLatencyMs: Double {
        guard sampleRateHz > 0 else { return 0 }
        let totalFrames = Double(bufferFrameSize + deviceLatencyFrames + streamLatencyFrames + safetyOffsetFrames)
        return (totalFrames / sampleRateHz) * 1000.0
    }

    /// Portion of latency caused purely by I/O buffer size in milliseconds.
    public var ioBufferLatencyMs: Double {
        guard sampleRateHz > 0 else { return 0 }
        return (Double(bufferFrameSize) / sampleRateHz) * 1000.0
    }

    /// Whether sample rate matches DJMAX RESPECT V native 48kHz audio engine without resampling.
    public var isNative48kHz: Bool {
        abs(sampleRateHz - 48_000.0) < 1.0
    }
}

public enum AudioOptimizerError: LocalizedError {
    case noDefaultOutputDevice
    case coreAudioStatus(OSStatus, String)

    public var errorDescription: String? {
        switch self {
        case .noDefaultOutputDevice:
            return "기본 macOS 오디오 출력 장치를 찾을 수 없습니다."
        case .coreAudioStatus(let status, let context):
            return "CoreAudio 오류 (\(context)): OSStatus \(status)"
        }
    }
}

public struct AudioOptimizer {
    public static func probeDefaultOutputDevice() throws -> AudioDeviceTelemetry {
        let deviceID = try defaultOutputDeviceID()
        let name = deviceName(for: deviceID) ?? "Unknown Output Device"
        let (transportLabel, isBT) = transportInfo(for: deviceID)
        let sampleRate = try nominalSampleRate(for: deviceID)
        let bufferFrames = (try? ioBufferFrameSize(for: deviceID)) ?? 512
        let (minBuf, maxBuf) = bufferFrameSizeRange(for: deviceID)
        let devLat = u32Property(
            deviceID: deviceID,
            selector: kAudioDevicePropertyLatency,
            scope: kAudioDevicePropertyScopeOutput
        ) ?? 0
        let safety = u32Property(
            deviceID: deviceID,
            selector: kAudioDevicePropertySafetyOffset,
            scope: kAudioDevicePropertyScopeOutput
        ) ?? 0
        let streamLat = firstOutputStreamLatency(for: deviceID) ?? 0

        return AudioDeviceTelemetry(
            deviceID: deviceID,
            deviceName: name,
            transportType: transportLabel,
            isBluetooth: isBT,
            sampleRateHz: sampleRate,
            bufferFrameSize: bufferFrames,
            minBufferFrameSize: minBuf,
            maxBufferFrameSize: maxBuf,
            deviceLatencyFrames: devLat,
            streamLatencyFrames: streamLat,
            safetyOffsetFrames: safety
        )
    }

    /// Switches the specified (or active default) macOS output device nominal sample rate to `targetHz`
    /// and returns the previous sample rate plus the exact device ID so WatchdogGuard restores the right hardware.
    @discardableResult
    public static func setNominalSampleRate(_ targetHz: Double, deviceID explicitDeviceID: AudioDeviceID? = nil) throws -> Double {
        let deviceID = try explicitDeviceID ?? defaultOutputDeviceID()
        let previousHz = try nominalSampleRate(for: deviceID)
        if abs(previousHz - targetHz) < 1.0 {
            return previousHz
        }

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var newRate: Float64 = targetHz
        let status = AudioObjectSetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<Float64>.size),
            &newRate
        )
        if status != noErr {
            throw AudioOptimizerError.coreAudioStatus(status, "샘플레이트 \(Int(targetHz))Hz 변경 실패")
        }
        return previousHz
    }

    /// Requests a specific CoreAudio hardware I/O buffer size (e.g. 32 / 64 / 128 frames, matching ASIO buffer guides)
    /// clamped safely to the output device's supported min/max frame range, and returns the previous buffer size.
    @discardableResult
    public static func setIOBufferFrameSize(_ requestedFrames: UInt32, deviceID explicitDeviceID: AudioDeviceID? = nil) throws -> UInt32 {
        let deviceID = try explicitDeviceID ?? defaultOutputDeviceID()
        let previousFrames = try ioBufferFrameSize(for: deviceID)
        let (minFrames, maxFrames) = bufferFrameSizeRange(for: deviceID)
        let clamped = min(max(requestedFrames, minFrames), maxFrames)
        if previousFrames == clamped {
            return previousFrames
        }

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyBufferFrameSize,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var target: UInt32 = clamped
        let status = AudioObjectSetPropertyData(
            deviceID,
            &address,
            0,
            nil,
            UInt32(MemoryLayout<UInt32>.size),
            &target
        )
        if status != noErr {
            throw AudioOptimizerError.coreAudioStatus(status, "오디오 버퍼 크기 \(clamped) frames 변경 실패")
        }
        return previousFrames
    }

    // MARK: - CoreAudio Helpers

    public static func defaultOutputDeviceID() throws -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &size,
            &deviceID
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else {
            throw AudioOptimizerError.noDefaultOutputDevice
        }
        return deviceID
    }

    private static func deviceName(for deviceID: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfName: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &cfName)
        guard status == noErr, let unwrapped = cfName?.takeUnretainedValue() else {
            return nil
        }
        return unwrapped as String
    }

    private static func transportInfo(for deviceID: AudioDeviceID) -> (String, Bool) {
        let raw = u32Property(
            deviceID: deviceID,
            selector: kAudioDevicePropertyTransportType,
            scope: kAudioObjectPropertyScopeGlobal
        ) ?? 0
        switch raw {
        case kAudioDeviceTransportTypeBuiltIn:
            return ("내장 오디오 (Built-in Low Latency)", false)
        case kAudioDeviceTransportTypeUSB:
            return ("USB DAC / 오디오 인터페이스", false)
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return ("블루투스 오디오 (리듬게임 비권장 · 고지연)", true)
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return ("외장 모니터 오디오 (HDMI / DisplayPort)", false)
        case kAudioDeviceTransportTypeThunderbolt:
            return ("Thunderbolt 오디오", false)
        default:
            return ("기타 오디오 출력", false)
        }
    }

    private static func nominalSampleRate(for deviceID: AudioDeviceID) throws -> Double {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyNominalSampleRate,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &rate)
        guard status == noErr else {
            throw AudioOptimizerError.coreAudioStatus(status, "NominalSampleRate 조회")
        }
        return rate
    }

    private static func ioBufferFrameSize(for deviceID: AudioDeviceID) throws -> UInt32 {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyBufferFrameSize,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var frames: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &frames)
        guard status == noErr else {
            throw AudioOptimizerError.coreAudioStatus(status, "BufferFrameSize 조회")
        }
        return frames
    }

    private static func bufferFrameSizeRange(for deviceID: AudioDeviceID) -> (UInt32, UInt32) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyBufferFrameSizeRange,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var range = AudioValueRange(mMinimum: 32, mMaximum: 4096)
        var size = UInt32(MemoryLayout<AudioValueRange>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &range)
        guard status == noErr else { return (32, 4096) }
        return (UInt32(range.mMinimum), UInt32(range.mMaximum))
    }

    private static func u32Property(
        deviceID: AudioDeviceID,
        selector: AudioObjectPropertySelector,
        scope: AudioObjectPropertyScope
    ) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(deviceID, &address) else { return nil }
        var val: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &val)
        return status == noErr ? val : nil
    }

    private static func firstOutputStreamLatency(for deviceID: AudioDeviceID) -> UInt32? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &dataSize) == noErr,
              dataSize >= MemoryLayout<AudioStreamID>.size else {
            return nil
        }
        let count = Int(dataSize) / MemoryLayout<AudioStreamID>.size
        var streams = [AudioStreamID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &dataSize, &streams) == noErr,
              let first = streams.first else {
            return nil
        }
        return u32Property(
            deviceID: first,
            selector: kAudioStreamPropertyLatency,
            scope: kAudioObjectPropertyScopeGlobal
        )
    }
}

/// Observes macOS CoreAudio default output device changes (e.g. plugging in wired earphones,
/// USB DACs, or AirPods) and notifies on the main queue so the launcher UI refreshes live.
public final class AudioOutputDeviceObserver {
    private var listenerBlock: AudioObjectPropertyListenerBlock?

    public init(onChange: @escaping @Sendable () -> Void) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { _, _ in
            onChange()
        }
        let status = AudioObjectAddPropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
        if status == noErr {
            self.listenerBlock = block
        }
    }

    deinit {
        guard let block = listenerBlock else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            DispatchQueue.main,
            block
        )
    }
}
