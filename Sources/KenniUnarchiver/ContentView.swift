import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var store: JobStore
    @State private var isDropTarget = false
    @AppStorage("askForDestination") private var askForDestination = false
    @AppStorage("revealWhenDone") private var revealWhenDone = true

    var body: some View {
        VStack(spacing: 0) {
            dropZone
                .padding(16)

            if !store.jobs.isEmpty {
                Divider()
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(store.jobs) { job in
                            JobRow(job: job)
                            Divider()
                        }
                    }
                }
            }

            Divider()
            footer
        }
        .frame(minWidth: 440, minHeight: 320)
        .onDrop(of: [.fileURL], isTargeted: $isDropTarget, perform: handleDrop)
        .sheet(isPresented: $store.showingNewArchive) {
            NewArchiveView()
                .environmentObject(store)
        }
    }

    private var dropZone: some View {
        VStack(spacing: 10) {
            Image(systemName: "archivebox")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(isDropTarget ? Color.accentColor : Color.secondary)
            Text("Drop RAR, ZIP, 7z or TAR archives here to extract")
                .font(.headline)
            HStack(spacing: 10) {
                Button("Choose Archive…") { store.chooseArchives() }
                Button("New Archive…") { store.showingNewArchive = true }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(maxHeight: store.jobs.isEmpty ? .infinity : nil)
        .padding(.vertical, 22)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    isDropTarget ? Color.accentColor : Color.secondary.opacity(0.4),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )
        )
    }

    private var footer: some View {
        HStack(spacing: 16) {
            Toggle("Ask where to extract", isOn: $askForDestination)
            Toggle("Show in Finder when done", isOn: $revealWhenDone)
            Spacer()
            if store.jobs.contains(where: { $0.status != .running }) {
                Button("Clear") { store.clearFinished() }
            }
        }
        .toggleStyle(.checkbox)
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !fileProviders.isEmpty else { return false }
        let store = self.store
        for provider in fileProviders {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in store.add([url]) }
            }
        }
        return true
    }
}

struct JobRow: View {
    @ObservedObject var job: Job
    @EnvironmentObject private var store: JobStore
    @State private var password = ""

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            statusIcon
                .font(.title2)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 5) {
                Text(job.title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                detail
            }

            Spacer(minLength: 8)
            actions
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    @ViewBuilder private var statusIcon: some View {
        switch job.status {
        case .running:
            ProgressView().controlSize(.small)
        case .done:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .needsPassword:
            Image(systemName: "lock.fill").foregroundStyle(.orange)
        case .failed:
            Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .cancelled:
            Image(systemName: "minus.circle").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var detail: some View {
        switch job.status {
        case .running:
            if let fraction = job.fraction {
                ProgressView(value: fraction)
            } else {
                ProgressView().progressViewStyle(.linear)
            }
            Text(job.currentItem.isEmpty ? busyLabel : job.currentItem)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
        case .done(let url):
            Text(job.isCreation ? "Created \(url.lastPathComponent)" : "Extracted to \(url.lastPathComponent)")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .needsPassword(let wrongAttempt):
            Text(wrongAttempt ? "That password did not work. Try again." : "This archive needs a password.")
                .font(.caption)
                .foregroundStyle(wrongAttempt ? Color.red : Color.secondary)
            HStack {
                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                    .onSubmit(unlock)
                Button("Unlock", action: unlock)
                    .disabled(password.isEmpty)
            }
        case .failed(let message):
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
                .textSelection(.enabled)
        case .cancelled:
            Text("Cancelled")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var actions: some View {
        switch job.status {
        case .running:
            Button("Cancel") { store.cancel(job) }
        case .done(let url):
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        case .failed, .cancelled:
            Button("Retry") { store.start(job) }
        case .needsPassword:
            Button {
                store.remove(job)
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help("Remove")
        }
    }

    private var busyLabel: String {
        let verb = job.isCreation ? "Creating" : "Extracting"
        guard let fraction = job.fraction else { return "\(verb)…" }
        return "\(verb)… \(Int(fraction * 100))%"
    }

    private func unlock() {
        guard !password.isEmpty else { return }
        let entered = password
        password = ""
        store.start(job, password: entered)
    }
}
