import Foundation
import CryptoKit

public struct PrebuiltEngineRelease: Sendable, Equatable {
    public static let defaultRepo = "hangyodong123/djmax-respect-v-on-macos"
    public static let defaultTag = "v0.1.0"

    public let tag: String
    public let archiveURL: URL
    public let checksumURL: URL

    public static func pinned(repo: String = defaultRepo, tag: String = defaultTag) -> PrebuiltEngineRelease {
        let base = "https://github.com/\(repo)/releases/download/\(tag)"
        return PrebuiltEngineRelease(
            tag: tag,
            archiveURL: URL(string: "\(base)/djmax-mac-engine-\(tag).tar.xz")!,
            checksumURL: URL(string: "\(base)/djmax-mac-engine-\(tag).tar.xz.sha256")!
        )
    }

    public static func parseSHA256Checksum(from text: String) -> String? {
        for line in text.split(whereSeparator: \.isNewline) {
            let token = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
            if token.count == 64, token.allSatisfy({ $0.isHexDigit }) {
                return token.lowercased()
            }
        }
        return nil
    }
}

public struct EngineInstallProgress: Sendable {
    public let phase: String
    public let fraction: Double?

    public init(phase: String, fraction: Double? = nil) {
        self.phase = phase
        self.fraction = fraction
    }
}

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
    case downloadFailed(String)
    case checksumUnavailable(String)
    case checksumMismatch(expected: String, actual: String)
    case rosettaRequired

    public var errorDescription: String? {
        switch self {
        case .wineBinaryNotFound(let track):
            return "\(track.displayName) 실행 파일을 찾을 수 없습니다. 먼저 엔진 설치를 실행해 주세요."
        case .installerScriptMissing(let path):
            return "엔진 설치 스크립트를 찾을 수 없습니다: \(path)"
        case .commandFailed(let code, let output):
            return "명령 실행 실패 (종료 코드 \(code)): \(output)"
        case .downloadFailed(let detail):
            return "엔진 다운로드 실패: \(detail)"
        case .checksumUnavailable(let url):
            return "릴리즈 SHA-256 무결성 검증 파일을 가져오지 못해 안전을 위해 설치를 중단했습니다 (\(url)). 네트워크 상태를 확인한 뒤 다시 시도해 주세요."
        case .checksumMismatch(let expected, let actual):
            return "다운로드 파일 무결성 검증 실패 (SHA-256 불일치: 예상 \(expected.prefix(12))..., 실제 \(actual.prefix(12))...)"
        case .rosettaRequired:
            return "Rosetta 2가 필요합니다. 터미널에서 `softwareupdate --install-rosetta --agree-to-license`를 실행한 뒤 다시 시도해 주세요."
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

        let winemetalIntegrated: Bool = {
            guard let bin = patchedBin ?? baselineBin else { return false }
            let wineRoot = URL(fileURLWithPath: bin).deletingLastPathComponent().deletingLastPathComponent()
            let unixSO = wineRoot.appendingPathComponent("lib/wine/x86_64-unix/winemetal.so")
            return FileManager.default.isExecutableFile(atPath: unixSO.path)
        }()
        let dxmtExists = winemetalIntegrated || findFile(named: "d3d11.dll", under: LauncherPaths.stockDXMTRootURL) != nil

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

    /// Ensures DXMT v0.81 is properly overlaid as Wine **builtin** DLLs (`x86_64-windows`, `i386-windows`,
    /// executable `x86_64-unix/winemetal.so`) inside the active Wine tree AND mirrored into the Bottle's
    /// `system32`/`syswow64` directories so Windows apps using `LOAD_LIBRARY_SEARCH_SYSTEM32` (like Steam CEF)
    /// always resolve the builtin DXMT PE stubs cleanly.
    public static func injectDXMTIntoBottle(bottleURL: URL, track: EngineTrack) throws -> [String] {
        var logs: [String] = []
        let fm = FileManager.default
        let dxmtRoot: URL = {
            if track == .djmaxPatched,
               fm.fileExists(atPath: LauncherPaths.patchedDXMTRootURL.path) {
                return LauncherPaths.patchedDXMTRootURL
            }
            return LauncherPaths.stockDXMTRootURL
        }()

        let wineBin = try resolveActiveWineBinary(for: track)
        let wineLibDir = wineBin.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lib/wine", isDirectory: true)
        let x64Win = wineLibDir.appendingPathComponent("x86_64-windows", isDirectory: true)
        let i386Win = wineLibDir.appendingPathComponent("i386-windows", isDirectory: true)
        let x64Unix = wineLibDir.appendingPathComponent("x86_64-unix", isDirectory: true)

        if fm.fileExists(atPath: dxmtRoot.path) {
            for dllName in ["winemetal.dll", "d3d11.dll", "dxgi.dll"] {
                if let src = findFile(named: dllName, under: dxmtRoot, pathContains: "x86_64-windows") {
                    let dst = x64Win.appendingPathComponent(dllName)
                    try? fm.removeItem(at: dst)
                    try fm.copyItem(at: src, to: dst)
                }
            }
            for dllName in ["d3d11.dll", "dxgi.dll"] {
                if let src32 = findFile(named: dllName, under: dxmtRoot, pathContains: "i386-windows") {
                    let dst = i386Win.appendingPathComponent(dllName)
                    try? fm.removeItem(at: dst)
                    try fm.copyItem(at: src32, to: dst)
                }
            }
            if let srcSO = findFile(named: "winemetal.so", under: dxmtRoot, pathContains: "x86_64-unix") {
                let dst = x64Unix.appendingPathComponent("winemetal.so")
                try? fm.removeItem(at: dst)
                try fm.copyItem(at: srcSO, to: dst)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dst.path)
            }
        } else {
            logs.append("[DXMT] 로컬 DXMT 디렉토리가 없어 엔진 내장 builtin DLL을 그대로 사용합니다.")
        }

        ensureBottleSystem32DXMT(bottleURL: bottleURL, wineBin: wineBin)
        logs.append("[DXMT] Wine builtin 엔진 오버레이 및 system32/syswow64 동기화 완료 (d3d11/dxgi/winemetal +x)")
        return logs
    }

    /// Mirrors the active engine's builtin DXMT PE DLLs into `system32` and `syswow64` if missing or stale.
    public static func ensureBottleSystem32DXMT(bottleURL: URL, wineBin: URL) {
        let fm = FileManager.default
        let wineLibDir = wineBin.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("lib/wine", isDirectory: true)
        let x64Win = wineLibDir.appendingPathComponent("x86_64-windows", isDirectory: true)
        let i386Win = wineLibDir.appendingPathComponent("i386-windows", isDirectory: true)

        let sys32 = bottleURL.appendingPathComponent("drive_c/windows/system32", isDirectory: true)
        let syswow64 = bottleURL.appendingPathComponent("drive_c/windows/syswow64", isDirectory: true)

        if fm.fileExists(atPath: sys32.path) {
            for dllName in ["winemetal.dll", "d3d11.dll", "dxgi.dll"] {
                let src = x64Win.appendingPathComponent(dllName)
                let dst = sys32.appendingPathComponent(dllName)
                if fm.fileExists(atPath: src.path) {
                    let srcSize = (try? fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.intValue
                    let dstSize = (try? fm.attributesOfItem(atPath: dst.path)[.size] as? NSNumber)?.intValue
                    if !fm.fileExists(atPath: dst.path) || srcSize != dstSize {
                        try? fm.removeItem(at: dst)
                        try? fm.copyItem(at: src, to: dst)
                    }
                }
            }
        }
        if fm.fileExists(atPath: syswow64.path) {
            for dllName in ["d3d11.dll", "dxgi.dll"] {
                let src = i386Win.appendingPathComponent(dllName)
                let dst = syswow64.appendingPathComponent(dllName)
                if fm.fileExists(atPath: src.path) {
                    let srcSize = (try? fm.attributesOfItem(atPath: src.path)[.size] as? NSNumber)?.intValue
                    let dstSize = (try? fm.attributesOfItem(atPath: dst.path)[.size] as? NSNumber)?.intValue
                    if !fm.fileExists(atPath: dst.path) || srcSize != dstSize {
                        try? fm.removeItem(at: dst)
                        try? fm.copyItem(at: src, to: dst)
                    }
                }
            }
        }
    }

    // MARK: - One-Click Prebuilt Engine Installer

    /// Downloads the verified prebuilt custom DJMAX Wine + DXMT + MacCoreASIO engine archive
    /// from GitHub Releases, validates its SHA-256 checksum, extracts cleanly with native macOS `tar`,
    /// strips quarantine flags, and installs into `~/Library/Application Support/DJMAXMac/Engines/wine-djmax-patched`.
    public static func downloadAndInstallPrebuiltEngine(
        release: PrebuiltEngineRelease = .pinned(),
        progress: @escaping @Sendable (EngineInstallProgress) -> Void
    ) async throws -> [String] {
        var logs: [String] = []
        let fm = FileManager.default

        progress(EngineInstallProgress(phase: "Rosetta 2 확인 중...", fraction: 0.02))
        if !isRosettaAvailable() {
            logs.append("[Rosetta 2] 미설치 감지 -> 자동 설치 시도 중...")
            let rosettaProc = Process()
            rosettaProc.executableURL = URL(fileURLWithPath: "/usr/sbin/softwareupdate")
            rosettaProc.arguments = ["--install-rosetta", "--agree-to-license"]
            rosettaProc.standardOutput = Pipe()
            rosettaProc.standardError = Pipe()
            try? rosettaProc.run()
            rosettaProc.waitUntilExit()
            guard isRosettaAvailable() else {
                throw EngineManagerError.rosettaRequired
            }
            logs.append("[Rosetta 2] 설치 완료")
        }

        let enginesDir = LauncherPaths.enginesRootURL
        let downloadsDir = enginesDir.appendingPathComponent(".downloads", isDirectory: true)
        try fm.createDirectory(at: downloadsDir, withIntermediateDirectories: true)

        progress(EngineInstallProgress(phase: "릴리즈 무결성 정보 확인 중...", fraction: 0.05))
        let expectedSHA: String = try await {
            var req = URLRequest(url: release.checksumURL)
            req.timeoutInterval = 20
            req.setValue("DJMAX-Mac-Launcher/0.1", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await URLSession.shared.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let text = String(data: data, encoding: .utf8),
                  let parsed = PrebuiltEngineRelease.parseSHA256Checksum(from: text) else {
                throw EngineManagerError.checksumUnavailable(release.checksumURL.absoluteString)
            }
            return parsed
        }()

        let archiveName = release.archiveURL.lastPathComponent
        let archiveFile = downloadsDir.appendingPathComponent(archiveName)
        let partFile = downloadsDir.appendingPathComponent("\(archiveName).part")

        var needsDownload = true
        if fm.fileExists(atPath: archiveFile.path) {
            if let existingSHA = try? sha256Hex(of: archiveFile), existingSHA == expectedSHA {
                needsDownload = false
                logs.append("[엔진] 검증된 캐시 파일 재사용: \(archiveName)")
            }
        }

        if needsDownload {
            progress(EngineInstallProgress(phase: "저지연 엔진 다운로드 준비 중...", fraction: 0.08))
            var request = URLRequest(url: release.archiveURL)
            request.timeoutInterval = 1800
            request.setValue("DJMAX-Mac-Launcher/0.1", forHTTPHeaderField: "User-Agent")

            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                throw EngineManagerError.downloadFailed("HTTP \(status) (\(release.archiveURL.absoluteString))")
            }

            let expectedBytes = http.expectedContentLength
            try? fm.removeItem(at: partFile)
            fm.createFile(atPath: partFile.path, contents: nil)
            let handle = try FileHandle(forWritingTo: partFile)
            var hasher = SHA256()
            var received: Int64 = 0
            var buffer = Data()
            buffer.reserveCapacity(256 * 1024)
            var lastReportBytes: Int64 = 0

            do {
                for try await byte in bytes {
                    buffer.append(byte)
                    if buffer.count >= 256 * 1024 {
                        handle.write(buffer)
                        hasher.update(data: buffer)
                        received += Int64(buffer.count)
                        buffer.removeAll(keepingCapacity: true)
                        if received - lastReportBytes >= 2 * 1024 * 1024 {
                            lastReportBytes = received
                            let recvMB = Double(received) / (1024.0 * 1024.0)
                            if expectedBytes > 0 {
                                let totalMB = Double(expectedBytes) / (1024.0 * 1024.0)
                                let ratio = min(1.0, Double(received) / Double(expectedBytes))
                                progress(EngineInstallProgress(
                                    phase: String(format: "엔진 다운로드 중... %.0f / %.0f MB (%.0f%%)", recvMB, totalMB, ratio * 100.0),
                                    fraction: 0.08 + ratio * 0.72
                                ))
                            } else {
                                progress(EngineInstallProgress(
                                    phase: String(format: "엔진 다운로드 중... %.0f MB", recvMB),
                                    fraction: nil
                                ))
                            }
                        }
                    }
                }
                if !buffer.isEmpty {
                    handle.write(buffer)
                    hasher.update(data: buffer)
                    received += Int64(buffer.count)
                }
                try handle.close()
            } catch {
                try? handle.close()
                try? fm.removeItem(at: partFile)
                throw EngineManagerError.downloadFailed(error.localizedDescription)
            }

            let actualSHA = hasher.finalize().map { String(format: "%02x", $0) }.joined()
            if actualSHA != expectedSHA {
                try? fm.removeItem(at: partFile)
                throw EngineManagerError.checksumMismatch(expected: expectedSHA, actual: actualSHA)
            }

            try? fm.removeItem(at: archiveFile)
            try fm.moveItem(at: partFile, to: archiveFile)
            let totalMB = Double(received) / (1024.0 * 1024.0)
            logs.append(String(format: "[엔진] 다운로드 및 SHA-256 무결성 검증 완료 (%.1f MB)", totalMB))
        }

        progress(EngineInstallProgress(phase: "엔진 압축 해제 및 배치 중... (약 20~40초)", fraction: 0.85))
        let stagingDir = enginesDir.appendingPathComponent(".staging-patched-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingDir) }

        let tarProc = Process()
        tarProc.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tarProc.arguments = ["-xf", archiveFile.path, "-C", stagingDir.path]
        let tarErr = Pipe()
        tarProc.standardOutput = Pipe()
        tarProc.standardError = tarErr
        try tarProc.run()
        tarProc.waitUntilExit()
        if tarProc.terminationStatus != 0 {
            let errText = String(data: tarErr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw EngineManagerError.commandFailed(tarProc.terminationStatus, errText.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        // Archive may extract either `wine-djmax-patched/bin/wine` or directly `bin/wine`.
        let extractedRoot: URL = {
            let nested = stagingDir.appendingPathComponent("wine-djmax-patched", isDirectory: true)
            if fm.fileExists(atPath: nested.appendingPathComponent("bin/wine").path) {
                return nested
            }
            return stagingDir
        }()
        guard fm.isExecutableFile(atPath: extractedRoot.appendingPathComponent("bin/wine").path) else {
            throw EngineManagerError.wineBinaryNotFound(.djmaxPatched)
        }

        progress(EngineInstallProgress(phase: "macOS 실행 권한 및 엔진 마무리 중...", fraction: 0.94))
        let targetDir = LauncherPaths.patchedWineRootURL
        let backupDir = enginesDir.appendingPathComponent(".backup-patched-\(UUID().uuidString)", isDirectory: true)
        var movedOldToBackup = false
        if fm.fileExists(atPath: targetDir.path) {
            try fm.moveItem(at: targetDir, to: backupDir)
            movedOldToBackup = true
        }
        do {
            try fm.moveItem(at: extractedRoot, to: targetDir)
            if movedOldToBackup {
                try? fm.removeItem(at: backupDir)
            }
        } catch {
            if movedOldToBackup, !fm.fileExists(atPath: targetDir.path) {
                try? fm.moveItem(at: backupDir, to: targetDir)
            }
            throw error
        }

        let xattrProc = Process()
        xattrProc.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattrProc.arguments = ["-dr", "com.apple.quarantine", targetDir.path]
        xattrProc.standardOutput = Pipe()
        xattrProc.standardError = Pipe()
        try? xattrProc.run()
        xattrProc.waitUntilExit()

        let manifest: [String: String] = [
            "engine_release": release.tag,
            "engine_archive": archiveName,
            "dxmt_tag": "v0.81",
            "installed_at": ISO8601DateFormatter().string(from: Date())
        ]
        if let manifestData = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys]) {
            try? manifestData.write(to: enginesDir.appendingPathComponent("manifest.json"), options: .atomic)
        }

        try? fm.removeItem(at: archiveFile)
        let wineBinPath = targetDir.appendingPathComponent("bin/wine").path
        let ver = queryWineVersion(binaryPath: wineBinPath) ?? "wine-11.0"
        progress(EngineInstallProgress(phase: "엔진 설치 완료 (\(ver))", fraction: 1.0))
        logs.append("[엔진] 커스텀 저지연 엔진 설치 완료: \(ver) + DXMT v0.81 + MacCoreASIO")
        return logs
    }

    private static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 1024 * 1024)
            guard !chunk.isEmpty else { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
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
