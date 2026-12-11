import Foundation

/// Finds the helper programs the app can use besides macOS's own bsdtar.
public enum Tools {
    /// Set by tests (or by anyone embedding the core) to force a location.
    public static var sevenZipOverride: URL?
    public static var rarOverride: URL?

    private static let lock = NSLock()
    private static var probed: [String: Bool] = [:]

    /// 7-Zip's console program. It opens password-protected RAR and 7z archives
    /// and creates 7z and ZIP archives. The app ships it in Contents/Helpers.
    public static func sevenZip() -> URL? {
        var candidates: [URL] = []
        if let sevenZipOverride { candidates.append(sevenZipOverride) }
        if let path = ProcessInfo.processInfo.environment["KENNI_7ZZ"] { candidates.append(URL(fileURLWithPath: path)) }
        candidates.append(Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/7zz"))
        // A 7-Zip the user installed themselves, e.g. with Homebrew (also covers Intel Macs).
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/7zz"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/7zz"))
        return candidates.first(where: runs)
    }

    /// RARLAB's own `rar` program, only if the user installed it. RAR is a
    /// proprietary format: nothing else is allowed to create RAR archives, and
    /// this project does not ship it.
    public static func rar() -> URL? {
        var candidates: [URL] = []
        if let rarOverride { candidates.append(rarOverride) }
        if let path = ProcessInfo.processInfo.environment["KENNI_RAR"] { candidates.append(URL(fileURLWithPath: path)) }
        candidates.append(URL(fileURLWithPath: "/opt/homebrew/bin/rar"))
        candidates.append(URL(fileURLWithPath: "/usr/local/bin/rar"))
        return candidates.first(where: runs)
    }

    /// True if the file exists and actually starts on this Mac (a helper built
    /// for another processor type exists but cannot run).
    private static func runs(_ url: URL) -> Bool {
        let path = url.path
        lock.lock()
        if let known = probed[path] {
            lock.unlock()
            return known
        }
        lock.unlock()

        var works = false
        if FileManager.default.isExecutableFile(atPath: path) {
            let probe = Process()
            probe.executableURL = url
            probe.arguments = []
            probe.standardInput = FileHandle.nullDevice
            probe.standardOutput = FileHandle.nullDevice
            probe.standardError = FileHandle.nullDevice
            if (try? probe.run()) != nil {
                probe.waitUntilExit()
                works = probe.terminationReason == .exit && probe.terminationStatus <= 1
            }
        }
        lock.lock()
        probed[path] = works
        lock.unlock()
        return works
    }
}
