import Foundation

/// Runs one helper program at a time and can stop it. Shared by extraction
/// and archive creation.
final class ToolRunner: @unchecked Sendable {
    struct Result {
        let status: Int32
        /// Everything the tool wrote to standard output (empty when `onOutput` was given).
        let output: Data
    }

    struct CouldNotStart: Error {}
    struct Cancelled: Error {}

    private static let ignoreBrokenPipes: Void = {
        // Writing a password to a helper that already quit must not kill the app.
        signal(SIGPIPE, SIG_IGN)
    }()

    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let running = process
        lock.unlock()
        if let running, running.isRunning { running.terminate() }
    }

    /// - Parameters:
    ///   - input: sent to the tool's standard input, then the input is closed.
    ///     Passwords travel this way so they never show up in the process list.
    ///   - onOutput: receives standard output in chunks as it arrives.
    ///   - onErrorLine: receives standard error line by line.
    func run(
        _ executable: URL,
        _ arguments: [String],
        input: Data? = nil,
        onOutput: ((Data) -> Void)? = nil,
        onErrorLine: ((String) -> Void)? = nil
    ) throws -> Result {
        _ = Self.ignoreBrokenPipes

        let tool = Process()
        tool.executableURL = executable
        tool.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        // The tools need a UTF-8 locale to handle non-English file names correctly.
        environment["LC_ALL"] = "en_US.UTF-8"
        environment["LANG"] = "en_US.UTF-8"
        tool.environment = environment

        let outPipe = Pipe()
        let errPipe = Pipe()
        let inPipe = input == nil ? nil : Pipe()
        tool.standardOutput = outPipe
        tool.standardError = errPipe
        if let inPipe {
            tool.standardInput = inPipe
        } else {
            tool.standardInput = FileHandle.nullDevice
        }

        lock.lock()
        if cancelled {
            lock.unlock()
            throw Cancelled()
        }
        do {
            try tool.run()
        } catch {
            lock.unlock()
            throw CouldNotStart()
        }
        process = tool
        lock.unlock()

        if let inPipe, let input {
            let writer = inPipe.fileHandleForWriting
            try? writer.write(contentsOf: input)
            try? writer.close()
        }

        // Both pipes are drained on their own threads so the tool can never block.
        let collected = DataBox()
        let readers = DispatchGroup()
        DispatchQueue.global(qos: .userInitiated).async(group: readers) {
            let handle = outPipe.fileHandleForReading
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                if let onOutput { onOutput(chunk) } else { collected.data.append(chunk) }
            }
        }
        DispatchQueue.global(qos: .userInitiated).async(group: readers) {
            let handle = errPipe.fileHandleForReading
            var buffer = Data()
            while true {
                let chunk = handle.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let newline = buffer.firstIndex(of: 0x0A) {
                    let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
                    buffer.removeSubrange(buffer.startIndex...newline)
                    onErrorLine?(line)
                }
            }
            if !buffer.isEmpty { onErrorLine?(String(decoding: buffer, as: UTF8.self)) }
        }

        tool.waitUntilExit()
        readers.wait()

        lock.lock()
        process = nil
        lock.unlock()
        return Result(status: tool.terminationStatus, output: collected.data)
    }
}

private final class DataBox: @unchecked Sendable {
    var data = Data()
}

/// Reads the "42%" progress figures that 7-Zip and rar print while working.
/// Only used from the single thread that reads the tool's output.
final class PercentReader: @unchecked Sendable {
    private var tail = ""
    private var lastReport = Date.distantPast
    private var lastValue = -1

    /// Returns a new fraction when the output contained a newer percentage.
    func consume(_ chunk: Data) -> Double? {
        tail += String(decoding: chunk, as: UTF8.self)
        if tail.count > 400 { tail = String(tail.suffix(400)) }
        guard let range = tail.range(of: #"(\d{1,3})%"#, options: [.regularExpression, .backwards]),
              let value = Int(tail[range].dropLast()), value <= 100 else { return nil }
        tail = String(tail[range.upperBound...])
        let now = Date()
        guard value != lastValue, now.timeIntervalSince(lastReport) > 0.05 else { return nil }
        lastValue = value
        lastReport = now
        return Double(value) / 100.0
    }
}
