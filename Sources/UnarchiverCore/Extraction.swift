import Foundation

public enum ExtractionError: Error, Equatable {
    /// /usr/bin/bsdtar is missing or could not be started.
    case toolMissing
    /// The archive needs a password and none was given.
    case passwordRequired
    /// A password was given but it was not accepted.
    case wrongPassword
    /// The archive uses encryption that libarchive cannot read (e.g. encrypted RAR / 7z).
    case encryptionUnsupported
    /// The destination folder cannot be written to.
    case destinationNotWritable(String)
    case cancelled
    /// Anything else; the text is what the extraction tool reported.
    case failed(String)
}

public struct ExtractionResult: Equatable {
    /// The extracted file or folder.
    public let output: URL
}

/// One extraction of one archive. Create it, call `run` on a background thread,
/// call `cancel` from anywhere to stop it.
///
/// Two engines are used:
/// - `bsdtar`, the libarchive tool that ships with macOS, for everything it can read.
/// - 7-Zip (see `Tools.sevenZip`), when a password is involved or bsdtar cannot
///   read a RAR / 7z / ZIP archive.
public final class Extraction: @unchecked Sendable {
    public static let toolPath = "/usr/bin/bsdtar"

    /// A stand-in used when the user gave no password. The tools are always handed
    /// *some* password, because without one they stop and ask for it on the
    /// terminal whenever the app or the tests were started from a terminal, which
    /// looks like a hang. Archives that are not encrypted simply ignore it, and
    /// encrypted ones report it as wrong.
    private static let noPassword = "kenni-unarchiver-no-password-given"

    /// Formats 7-Zip takes over for. Tarballs stay with bsdtar.
    private static let sevenZipFormats: Set<String> = ["rar", "7z", "zip", "cbr", "cbz", "cb7", "jar", "iso", "cab", "001"]

    private let runner = ToolRunner()

    public init() {}

    public func cancel() {
        runner.cancel()
    }

    /// Extracts `archive` into `destinationParent` (default: the archive's own folder).
    ///
    /// If the archive holds a single top-level item, that item is placed directly
    /// in the destination. Otherwise a folder named after the archive is created.
    /// Existing files are never overwritten; a number is added to the name instead.
    ///
    /// - Parameter progress: called from a background thread with a fraction
    ///   (nil when the total is unknown) and the item being written (may be empty).
    public func run(
        archive: URL,
        destinationParent: URL? = nil,
        password: String? = nil,
        progress: (@Sendable (Double?, String) -> Void)? = nil
    ) throws -> ExtractionResult {
        let fm = FileManager.default
        let parent = destinationParent ?? archive.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: parent.path) else {
            throw ExtractionError.destinationNotWritable(parent.path)
        }

        // Everything is first extracted into a hidden staging folder on the same
        // volume, then moved into place, so a failed run leaves nothing behind.
        let staging = parent.appendingPathComponent(".kenni-unarchiver-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        } catch {
            throw ExtractionError.destinationNotWritable(parent.path)
        }
        var keepStaging = false
        defer { if !keepStaging { try? fm.removeItem(at: staging) } }

        let supplied = password.flatMap { $0.isEmpty || $0.contains("\n") ? nil : $0 }
        let sevenZip = Self.sevenZipFormats.contains(archive.pathExtension.lowercased()) ? Tools.sevenZip() : nil

        if let sevenZip, supplied != nil {
            // A real password only ever goes to 7-Zip, through its standard input.
            try extractWithSevenZip(sevenZip, archive: archive, into: staging, password: supplied, progress: progress)
        } else {
            do {
                try extractWithBsdtar(archive: archive, into: staging, password: supplied, progress: progress)
            } catch let error as ExtractionError {
                guard let sevenZip, error != .cancelled else { throw error }
                // bsdtar could not read it (often: encrypted). Start clean and let 7-Zip try.
                try? fm.removeItem(at: staging)
                try fm.createDirectory(at: staging, withIntermediateDirectories: false)
                try extractWithSevenZip(sevenZip, archive: archive, into: staging, password: supplied, progress: progress)
            }
        }

        if runner.isCancelled { throw ExtractionError.cancelled }
        let produced = (try? fm.contentsOfDirectory(atPath: staging.path)) ?? []
        if produced.isEmpty { throw ExtractionError.failed("The archive is empty.") }

        // Files from a downloaded archive stay marked as downloaded, the same
        // way Archive Utility does it, so Gatekeeper still checks them.
        if let quarantine = Quarantine.value(of: archive) {
            Quarantine.apply(quarantine, under: staging)
        }

        let output: URL
        do {
            if produced.count == 1 {
                output = Naming.uniqueURL(in: parent, name: produced[0])
                try fm.moveItem(at: staging.appendingPathComponent(produced[0]), to: output)
            } else {
                output = Naming.uniqueURL(in: parent, name: Naming.baseName(forArchive: archive))
                try fm.moveItem(at: staging, to: output)
                keepStaging = true
            }
        } catch {
            throw ExtractionError.failed(error.localizedDescription)
        }

        progress?(1.0, "")
        return ExtractionResult(output: output)
    }

    // MARK: - bsdtar

    private func extractWithBsdtar(
        archive: URL, into staging: URL, password: String?,
        progress: (@Sendable (Double?, String) -> Void)?
    ) throws {
        let bsdtar = URL(fileURLWithPath: Self.toolPath)
        guard FileManager.default.isExecutableFile(atPath: bsdtar.path) else { throw ExtractionError.toolMissing }

        let total = countEntries(archive: archive, password: password)
        if runner.isCancelled { throw ExtractionError.cancelled }

        let arguments = ["-x", "-v", "-f", archive.path, "-C", staging.path,
                         "--passphrase", password ?? Self.noPassword]
        let state = RunState()
        let result = try runTool(bsdtar, arguments, onErrorLine: { line in
            state.consume(line: line)
            guard let progress, line.hasPrefix("x ") else { return }
            let now = Date()
            guard now.timeIntervalSince(state.lastReport) > 0.05 else { return }
            state.lastReport = now
            let fraction = total.map { min(1.0, Double(state.extracted) / Double(max($0, 1))) }
            progress(fraction, String(line.dropFirst(2)))
        })

        // Any error means nothing is kept: a half-read or undecryptable archive
        // can leave behind files full of garbage, which is worse than no files.
        guard result.status != 0 else { return }
        if state.sawPassphraseProblem {
            throw password == nil ? ExtractionError.passwordRequired : ExtractionError.wrongPassword
        }
        if state.sawUnsupportedEncryption { throw ExtractionError.encryptionUnsupported }
        var message = state.problems.suffix(3).joined(separator: "\n")
        if message.isEmpty { message = "The file could not be read as an archive." }
        if ["rar", "7z", "cbr"].contains(archive.pathExtension.lowercased()) {
            message += "\nIf this archive is password-protected, it cannot be opened without the 7-Zip helper."
        }
        throw ExtractionError.failed(message)
    }

    /// Number of entries, for the progress bar. nil when it is not worth a
    /// second pass (compressed tarballs must be fully decompressed to be listed).
    private func countEntries(archive: URL, password: String?) -> Int? {
        let quickToList: Set<String> = ["rar", "zip", "7z", "cbr", "cbz", "jar", "iso", "cab", "tar"]
        guard quickToList.contains(archive.pathExtension.lowercased()) else { return nil }
        let arguments = ["-t", "-f", archive.path, "--passphrase", password ?? Self.noPassword]
        guard let result = try? runTool(URL(fileURLWithPath: Self.toolPath), arguments), result.status == 0 else { return nil }
        let count = result.output.reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
        return count > 0 ? count : nil
    }

    // MARK: - 7-Zip

    private func extractWithSevenZip(
        _ sevenZip: URL, archive: URL, into staging: URL, password: String?,
        progress: (@Sendable (Double?, String) -> Void)?
    ) throws {
        // -y: never ask questions, -bso0: no file list, -bsp1: progress on standard output.
        let arguments = ["x", "-y", "-bso0", "-bsp1", "-sccUTF-8", "-o" + staging.path, archive.path]
        let percent = PercentReader()
        let problems = ProblemLog()
        let result = try runTool(
            sevenZip, arguments,
            input: Data(((password ?? Self.noPassword) + "\n").utf8),
            onOutput: { chunk in
                if let fraction = percent.consume(chunk) { progress?(fraction, "") }
            },
            onErrorLine: { problems.add($0) }
        )

        // 0 = fine, 1 = finished with warnings (files are intact), 2 and up = errors.
        guard result.status > 1 else { return }
        let text = problems.lines.joined(separator: "\n")
        if text.localizedCaseInsensitiveContains("wrong password") {
            throw password == nil ? ExtractionError.passwordRequired : ExtractionError.wrongPassword
        }
        let message = problems.lines.suffix(3).joined(separator: "\n")
        throw ExtractionError.failed(message.isEmpty ? "The file could not be read as an archive." : message)
    }

    // MARK: - Running tools

    private func runTool(
        _ executable: URL, _ arguments: [String], input: Data? = nil,
        onOutput: ((Data) -> Void)? = nil, onErrorLine: ((String) -> Void)? = nil
    ) throws -> ToolRunner.Result {
        do {
            return try runner.run(executable, arguments, input: input, onOutput: onOutput, onErrorLine: onErrorLine)
        } catch is ToolRunner.Cancelled {
            throw ExtractionError.cancelled
        } catch {
            throw ExtractionError.toolMissing
        }
    }
}

/// Collects the error lines a tool prints. Only touched from the single thread
/// that reads the tool's error stream, then read after the tool has finished.
final class ProblemLog: @unchecked Sendable {
    private(set) var lines: [String] = []

    func add(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        lines.append(trimmed)
        if lines.count > 20 { lines.removeFirst(lines.count - 20) }
    }
}

/// What we learn from bsdtar's messages while it runs. Only touched from the
/// single thread that reads the tool's error stream.
private final class RunState: @unchecked Sendable {
    var extracted = 0
    var lastReport = Date.distantPast
    var sawPassphraseProblem = false
    var sawUnsupportedEncryption = false
    var problems: [String] = []

    func consume(line: String) {
        let isEntry = line.hasPrefix("x ")
        if isEntry { extracted += 1 }

        let lower = line.lowercased()
        if lower.contains("passphrase required") || lower.contains("incorrect passphrase") {
            sawPassphraseProblem = true
        }
        if lower.contains("encryption support unavailable")
            || lower.contains("encryption is not supported")
            || lower.contains("encrypted file is unsupported")
            || lower.contains("currently not supported") && lower.contains("encrypt") {
            sawUnsupportedEncryption = true
        }

        // "x path" is normal progress; "x path: message" and "bsdtar: message" are problems.
        if !isEntry || line.contains(": ") {
            if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                problems.append(isEntry ? String(line.dropFirst(2)) : line)
                if problems.count > 20 { problems.removeFirst(problems.count - 20) }
            }
        }
    }
}
