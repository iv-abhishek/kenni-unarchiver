import Foundation

public enum ArchiveFormat: String, CaseIterable, Sendable {
    case sevenZip = "7z"
    case zip
    case rar

    public var fileExtension: String { rawValue }

    public var displayName: String {
        switch self {
        case .sevenZip: return "7z"
        case .zip: return "ZIP"
        case .rar: return "RAR"
        }
    }

    /// Whether the archive's list of file names can be encrypted too.
    public var canHideFileNames: Bool { self != .zip }

    /// Formats this Mac can create right now. 7z and ZIP need the 7-Zip helper;
    /// RAR needs RARLAB's own `rar` program installed by the user.
    public static var available: [ArchiveFormat] {
        var formats: [ArchiveFormat] = []
        if Tools.sevenZip() != nil { formats += [.sevenZip, .zip] }
        if Tools.rar() != nil { formats.append(.rar) }
        return formats
    }
}

public struct CreationOptions: Equatable, Sendable {
    public var format: ArchiveFormat
    /// nil or empty = no encryption. 7z and ZIP use AES-256, RAR uses its own AES-256.
    public var password: String?
    /// Also encrypt the list of file names (7z and RAR only).
    public var hideFileNames: Bool

    public init(format: ArchiveFormat, password: String? = nil, hideFileNames: Bool = false) {
        self.format = format
        self.password = password
        self.hideFileNames = hideFileNames
    }
}

public enum CreationError: Error, Equatable {
    /// The program needed for this format is not available on this Mac.
    case toolMissing(ArchiveFormat)
    case nothingToAdd
    /// The password cannot be used; the text says why.
    case invalidPassword(String)
    case destinationNotWritable(String)
    case cancelled
    case failed(String)
}

/// Creates one archive. Call `run` on a background thread, `cancel` from anywhere.
public final class ArchiveCreation: @unchecked Sendable {
    private let runner = ToolRunner()

    public init() {}

    public func cancel() {
        runner.cancel()
    }

    /// Packs `items` (files and folders) into a new archive at `output`.
    /// An existing file at `output` is replaced, but only after the new archive
    /// was written completely.
    public func run(
        items: [URL],
        output: URL,
        options: CreationOptions,
        progress: (@Sendable (Double?) -> Void)? = nil
    ) throws -> URL {
        let fm = FileManager.default
        let existing = items.filter { fm.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { throw CreationError.nothingToAdd }

        let password = options.password.flatMap { $0.isEmpty ? nil : $0 }
        if let password {
            if password.contains("\n") || password.contains("\r") {
                throw CreationError.invalidPassword("A password cannot contain line breaks.")
            }
            // The ZIP format has no agreed way to store other characters in passwords.
            if options.format == .zip, !password.allSatisfy({ $0.isASCII }) {
                throw CreationError.invalidPassword("ZIP passwords can only use English letters, digits and symbols. Use 7z for other characters.")
            }
        }

        let folder = output.deletingLastPathComponent()
        guard fm.isWritableFile(atPath: folder.path) else {
            throw CreationError.destinationNotWritable(folder.path)
        }
        // Written under a temporary name first; the tools add the extension
        // themselves if it is missing, so the temporary name keeps it.
        let temporary = folder.appendingPathComponent(".kenni-new-\(UUID().uuidString).\(options.format.fileExtension)")
        defer { try? fm.removeItem(at: temporary) }

        let executable: URL
        var arguments: [String]
        switch options.format {
        case .sevenZip, .zip:
            guard let sevenZip = Tools.sevenZip() else { throw CreationError.toolMissing(options.format) }
            executable = sevenZip
            arguments = ["a", "-y", "-bso0", "-bsp1", "-sccUTF-8", "-xr!.DS_Store"]
            arguments.append(options.format == .zip ? "-tzip" : "-t7z")
            if password != nil {
                // A bare -p makes 7-Zip read the password from standard input.
                arguments.append("-p")
                if options.format == .zip {
                    arguments.append("-mem=AES256")
                } else if options.hideFileNames {
                    arguments.append("-mhe=on")
                }
            }
            arguments.append(temporary.path)
            arguments += existing.map(\.path)
        case .rar:
            guard let rar = Tools.rar() else { throw CreationError.toolMissing(.rar) }
            executable = rar
            // -ep1: store names relative to each added item, -r: include subfolders.
            arguments = ["a", "-y", "-ep1", "-r", "-x*.DS_Store"]
            if password != nil {
                // Bare -hp / -p make rar read the password from standard input.
                arguments.append(options.hideFileNames ? "-hp" : "-p")
            }
            arguments.append("--")
            arguments.append(temporary.path)
            arguments += existing.map(\.path)
        }

        // The tools may ask for the password twice (enter + verify).
        let input = password.map { Data("\($0)\n\($0)\n".utf8) }
        let percent = PercentReader()
        let problems = ProblemLog()
        let result: ToolRunner.Result
        do {
            result = try runner.run(
                executable, arguments, input: input,
                onOutput: { chunk in
                    if let fraction = percent.consume(chunk) { progress?(fraction) }
                },
                onErrorLine: { problems.add($0) }
            )
        } catch is ToolRunner.Cancelled {
            throw CreationError.cancelled
        } catch {
            throw CreationError.toolMissing(options.format)
        }

        if runner.isCancelled { throw CreationError.cancelled }
        // Both tools: 0 = fine, 1 = warnings (e.g. a file could not be read) - treated
        // as failure here, because a silently incomplete archive is worse than none.
        guard result.status == 0, fm.fileExists(atPath: temporary.path) else {
            let message = problems.lines.suffix(3).joined(separator: "\n")
            throw CreationError.failed(message.isEmpty ? "The archive could not be created." : message)
        }

        do {
            if fm.fileExists(atPath: output.path) { try fm.removeItem(at: output) }
            try fm.moveItem(at: temporary, to: output)
        } catch {
            throw CreationError.failed(error.localizedDescription)
        }
        progress?(1.0)
        return output
    }
}
