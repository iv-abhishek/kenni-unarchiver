import AppKit
import SwiftUI
import UnarchiverCore

/// One archive being extracted or created, as shown in the list.
@MainActor
final class Job: ObservableObject, Identifiable {
    enum Kind {
        case extract(archive: URL)
        case create(items: [URL], output: URL, options: CreationOptions)
    }

    enum Status: Equatable {
        case running
        case done(URL)
        case needsPassword(wrongAttempt: Bool)
        case failed(String)
        case cancelled
    }

    let id = UUID()
    let kind: Kind
    @Published var status: Status = .running
    @Published var fraction: Double?
    @Published var currentItem = ""
    /// Stops the running tool, if any.
    var cancelAction: (() -> Void)?
    /// Where to extract; nil means next to the archive.
    var destination: URL?

    init(kind: Kind) {
        self.kind = kind
    }

    var title: String {
        switch kind {
        case .extract(let archive): return archive.lastPathComponent
        case .create(_, let output, _): return output.lastPathComponent
        }
    }

    var isCreation: Bool {
        if case .create = kind { return true }
        return false
    }
}

@MainActor
final class JobStore: ObservableObject {
    static let shared = JobStore()

    @Published var jobs: [Job] = []
    @Published var showingNewArchive = false

    // The two checkboxes in the window footer write these settings.
    private var askForDestination: Bool { UserDefaults.standard.bool(forKey: "askForDestination") }
    private var revealWhenDone: Bool { UserDefaults.standard.object(forKey: "revealWhenDone") as? Bool ?? true }

    // MARK: Extracting

    func chooseArchives() {
        let panel = NSOpenPanel()
        panel.title = "Choose archives to extract"
        panel.prompt = "Extract"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK { add(panel.urls) }
    }

    func add(_ urls: [URL]) {
        var isDirectory: ObjCBool = false
        let files = urls.filter {
            $0.isFileURL && FileManager.default.fileExists(atPath: $0.path, isDirectory: &isDirectory) && !isDirectory.boolValue
        }
        guard !files.isEmpty else { return }

        var destination: URL?
        if askForDestination {
            guard let chosen = chooseFolder(message: "Choose where to extract") else { return }
            destination = chosen
        }
        for file in files {
            let job = Job(kind: .extract(archive: file))
            job.destination = destination
            jobs.insert(job, at: 0)
            startExtraction(job, archive: file, password: nil)
        }
    }

    /// Runs (or re-runs) a job. `password` is only used when extracting.
    func start(_ job: Job, password: String? = nil) {
        switch job.kind {
        case .extract(let archive):
            startExtraction(job, archive: archive, password: password)
        case .create(let items, let output, let options):
            startCreation(job, items: items, output: output, options: options)
        }
    }

    private func startExtraction(_ job: Job, archive: URL, password: String?) {
        let extraction = Extraction()
        begin(job) { extraction.cancel() }
        let destination = job.destination

        Task.detached(priority: .userInitiated) {
            let outcome: Job.Status
            do {
                let result = try extraction.run(archive: archive, destinationParent: destination, password: password) { fraction, item in
                    Task { @MainActor in
                        guard job.status == .running else { return }
                        job.fraction = fraction
                        job.currentItem = item
                    }
                }
                outcome = .done(result.output)
            } catch let error as ExtractionError {
                switch error {
                case .passwordRequired: outcome = .needsPassword(wrongAttempt: false)
                case .wrongPassword: outcome = .needsPassword(wrongAttempt: true)
                case .cancelled: outcome = .cancelled
                case .encryptionUnsupported:
                    outcome = .failed("This archive is password-protected, and the 7-Zip helper needed to open it is not available on this Mac.")
                case .destinationNotWritable(let path):
                    outcome = .failed("Cannot write to \(path). Turn on \"Ask where to extract\" and choose another folder.")
                case .toolMissing:
                    outcome = .failed("The extraction tool could not be started.")
                case .failed(let message):
                    outcome = .failed(message)
                }
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            await self.finish(job, outcome)
        }
    }

    // MARK: Creating

    func createArchive(items: [URL], output: URL, options: CreationOptions) {
        let job = Job(kind: .create(items: items, output: output, options: options))
        jobs.insert(job, at: 0)
        startCreation(job, items: items, output: output, options: options)
    }

    private func startCreation(_ job: Job, items: [URL], output: URL, options: CreationOptions) {
        let creation = ArchiveCreation()
        begin(job) { creation.cancel() }

        Task.detached(priority: .userInitiated) {
            let outcome: Job.Status
            do {
                let made = try creation.run(items: items, output: output, options: options) { fraction in
                    Task { @MainActor in
                        guard job.status == .running else { return }
                        job.fraction = fraction
                    }
                }
                outcome = .done(made)
            } catch let error as CreationError {
                switch error {
                case .cancelled: outcome = .cancelled
                case .nothingToAdd: outcome = .failed("The chosen files no longer exist.")
                case .invalidPassword(let reason): outcome = .failed(reason)
                case .destinationNotWritable(let path): outcome = .failed("Cannot write to \(path). Choose another folder.")
                case .toolMissing(let format):
                    outcome = .failed("The program needed to create \(format.displayName) archives is not available on this Mac.")
                case .failed(let message): outcome = .failed(message)
                }
            } catch {
                outcome = .failed(error.localizedDescription)
            }
            await self.finish(job, outcome)
        }
    }

    // MARK: Shared

    private func begin(_ job: Job, cancel: @escaping () -> Void) {
        job.cancelAction = cancel
        job.status = .running
        job.fraction = nil
        job.currentItem = ""
    }

    private func finish(_ job: Job, _ outcome: Job.Status) {
        job.cancelAction = nil
        job.status = outcome
        if case .done(let url) = outcome, revealWhenDone {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func cancel(_ job: Job) {
        job.cancelAction?()
    }

    func remove(_ job: Job) {
        job.cancelAction?()
        jobs.removeAll { $0.id == job.id }
    }

    func clearFinished() {
        jobs.removeAll { $0.status != .running }
    }

    private func chooseFolder(message: String) -> URL? {
        let panel = NSOpenPanel()
        panel.message = message
        panel.prompt = "Extract Here"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}
