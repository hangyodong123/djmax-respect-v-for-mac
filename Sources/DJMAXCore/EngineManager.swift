import Foundation

public struct EngineStatus: Codable, Sendable, Equatable {
    public let rosettaInstalled: Bool
    public let baselineWineAvailable: Bool
    public let baselineWineVersion: String?
    public let baselineWineBinaryPath: String?
    public let patchedWineAvailable: Bool
    public let patchedWineBinaryPath: String?
    public let dxmtAvailable: Bool
    public let dxmtVersion: String?
    public let winemetalIntegrated: Bool
}

public enum EngineManagerError: LocalizedError {
    case wineBinaryNotFound(EngineTrack)
    case installerScriptMissing(String)
    case commandFailed(Int32, String)

    public var errorDescription: String? {
        switch self {
        case .wineBinaryNotFound(let track):
            return "\(track.displayName) 실행 파일을 찾을 수 없습니다. 먼저 엔진 설치를 실행해 주세요."
        case .installerScriptMissing(let path):
            return "엔진 설치 스크립트를 찾을 수 없습니다: \(path)"
        case .commandFailed(let code, let output):
            return "명령 실행 실패 (종료 코드 \(code)): \(output)"
        }
    }
}

public struct EngineManager {
    public static func inspectStatus() -> EngineStatus {
        let rosetta = isRosettaAvailable()
        let baselineBin = locateWineBinary(in: LauncherPaths.stockWineRootURL)
        let patchedBin = locateWineBinary(in: LauncherPaths.patchedWineRootURL)
        let wineVer = baselineBin.flatMap { queryWineVersion(binaryPath: $0) }

        let manifestURL = LauncherPaths.enginesRootURL.appendingPathComponent("manifest.json")
        var dxmtVer: String?
        if let data = try? Data(contentsOf: manifestURL),
           let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            dxmtVer = dict["dxmt_tag"] as? String
        }

        let dxmtExists = findFile(named: "d3d11.dll", under: LauncherPaths.stockDXMTRootURL) != nil
        let winemetalIntegrated: Bool = {
            guard let bin = baselineBin else { return false }
            let wineRoot = URL(fileURLWithPath: bin).deletingLastPathComponent().deletingLastPathComponent()
            let unixSO = wineRoot.appendingPathComponent("lib/wine/x86_64-unix/winemetal.so")
            return FileManager.default.fileExists(atPath: unixSO.path)
        }()

        return EngineStatus(
            rosettaInstalled: rosetta,
            baselineWineAvailable: baselineBin != nil,
            baselineWineVersion: wineVer,
            baselineWineBinaryPath: baselineBin,
            patchedWineAvailable: patchedBin != nil,
            patchedWineBinaryPath: patchedBin,
            dxmtAvailable: dxmtExists,
            dxmtVersion: dxmtVer,
            winemetalIntegrated: winemetalIntegrated
        )
    }

    public static func resolveActiveWineBinary(for track: EngineTrack) throws -> URL {
        switch track {
        case .djmaxPatched:
            if let patched = locateWineBinary(in: LauncherPaths.patchedWineRootURL) {
                return URL(fileURLWithPath: patched)
            }
            // Graceful fallback to baseline if patched engine hasn't been compiled yet
            if let baseline = locateWineBinary(in: LauncherPaths.stockWineRootURL) {
                return URL(fileURLWithPath: baseline)
            }
            throw EngineManagerError.wineBinaryNotFound(track)
        case .stockBaseline:
            if let baseline = locateWineBinary(in: LauncherPaths.stockWineRootURL) {
                return URL(fileURLWithPath: baseline)
            }
            throw EngineManagerError.wineBinaryNotFound(track)
        }
    }

    /// Injects DXMT DLLs (`winemetal.dll`, `d3d11.dll`, `dxgi.dll`) into a specific Wine Bottle's `system32` (& `syswow64`).
    public static func injectDXMTIntoBottle(bottleURL: URL, track: EngineTrack) throws -> [String] {
        var logs: [String] = []
        let dxmtRoot: URL = {
            if track == .djmaxPatched,
               FileManager.default.fileExists(atPath: LauncherPaths.patchedDXMTRootURL.path) {
                return LauncherPaths.patchedDXMTRootURL
            }
            return LauncherPaths.stockDXMTRootURL
        }()

        guard FileManager.default.fileExists(atPath: dxmtRoot.path) else {
            logs.append("[DXMT] 로컬 DXMT 디렉토리가 아직 없어 Bottle DLL 복사를 건너뜁니다.")
            return logs
        }

        let sys32 = bottleURL.appendingPathComponent("drive_c/windows/system32", isDirectory: true)
        try FileManager.default.createDirectory(at: sys32, withIntermediateDirectories: true)

        for dllName in ["winemetal.dll", "d3d11.dll", "dxgi.dll"] {
            if let src = findFile(named: dllName, under: dxmtRoot, pathContains: "x86_64-windows") ?? findFile(named: dllName, under: dxmtRoot) {
                let dst = sys32.appendingPathComponent(dllName)
                if FileManager.default.fileExists(atPath: dst.path) {
                    try FileManager.default.removeItem(at: dst)
                }
                try FileManager.default.copyItem(at: src, to: dst)
                logs.append("[DXMT] system32/\(dllName) 주입 완료")
            }
        }

        let syswow64 = bottleURL.appendingPathComponent("drive_c/windows/syswow64", isDirectory: true)
        if FileManager.default.fileExists(atPath: syswow64.path) {
            for dllName in ["d3d11.dll", "dxgi.dll"] {
                if let src32 = findFile(named: dllName, under: dxmtRoot, pathContains: "i386-windows") {
                    let dst = syswow64.appendingPathComponent(dllName)
                    try? FileManager.default.removeItem(at: dst)
                    try? FileManager.default.copyItem(at: src32, to: dst)
                    logs.append("[DXMT] syswow64/\(dllName) (32-bit) 주입 완료")
                }
            }
        }
        return logs
    }

    // MARK: - Helpers

    public static func isRosettaAvailable() -> Bool {
        if FileManager.default.fileExists(atPath: "/Library/Apple/usr/share/rosetta/rosetta") {
            return true
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/arch")
        proc.arguments = ["-x86_64", "/usr/bin/true"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    public static func locateWineBinary(in rootURL: URL) -> String? {
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isExecutableKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        var fallbackWine64: String?
        for case let fileURL as URL in enumerator {
            let last = fileURL.lastPathComponent
            let parent = fileURL.deletingLastPathComponent().lastPathComponent
            guard parent == "bin" else { continue }
            if last == "wine", FileManager.default.isExecutableFile(atPath: fileURL.path) {
                return fileURL.path
            }
            if last == "wine64", FileManager.default.isExecutableFile(atPath: fileURL.path) {
                fallbackWine64 = fileURL.path
            }
        }
        return fallbackWine64
    }

    private static func queryWineVersion(binaryPath: String) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binaryPath)
        proc.arguments = ["--version"]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
        } catch {
            return nil
        }
    }

    private static func findFile(named targetName: String, under root: URL, pathContains: String? = nil) -> URL? {
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
            return nil
        }
        for case let url as URL in enumerator where url.lastPathComponent == targetName {
            if let sub = pathContains, !url.path.contains(sub) {
                continue
            }
            return url
        }
        return nil
    }
}
