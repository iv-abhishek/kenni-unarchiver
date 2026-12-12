import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UnarchiverCore

/// The "New Archive" sheet: pick files, a format and an optional password.
struct NewArchiveView: View {
    @EnvironmentObject private var store: JobStore
    @Environment(\.dismiss) private var dismiss

    @State private var items: [URL] = []
    @State private var formats: [ArchiveFormat] = ArchiveFormat.available
    @State private var format: ArchiveFormat = ArchiveFormat.available.first ?? .sevenZip
    @State private var password = ""
    @State private var repeatedPassword = ""
    @State private var hideFileNames = true
    @State private var isDropTarget = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Archive")
                .font(.title3.weight(.semibold))

            if formats.isEmpty {
                Text("Creating archives needs the 7-Zip helper, which is not available on this Mac. Installing 7-Zip with Homebrew (brew install sevenzip) enables it.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }
            } else {
                itemList
                formatSection
                passwordSection
                if let problem {
                    Text(problem)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                    Button("Create…", action: create)
                        .keyboardShortcut(.defaultAction)
                        .disabled(items.isEmpty || problem != nil)
                }
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    // MARK: Sections

    private var itemList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                if items.isEmpty {
                    Text("Drop files and folders here")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(items, id: \.self) { item in
                                HStack(spacing: 6) {
                                    Image(systemName: isFolder(item) ? "folder" : "doc")
                                        .foregroundStyle(.secondary)
                                    Text(item.lastPathComponent)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button {
                                        items.removeAll { $0 == item }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Remove from list")
                                }
                            }
                        }
                        .padding(8)
                    }
                }
            }
            .frame(height: 130)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(
                        isDropTarget ? Color.accentColor : Color.secondary.opacity(0.4),
                        style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                    )
            )
            .onDrop(of: [.fileURL], isTargeted: $isDropTarget, perform: handleDrop)

            Button("Add Files or Folders…", action: chooseItems)
        }
    }

    private var formatSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("Format", selection: $format) {
                ForEach(formats, id: \.self) { option in
                    Text(option.displayName).tag(option)
                }
            }
            .pickerStyle(.segmented)

            Text(formatNote)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !formats.contains(.rar) {
                Text("RAR is a proprietary format, so only RARLAB's own rar program may create it. Download RAR for macOS from rarlab.com, copy its rar file into /usr/local/bin, and RAR appears here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var passwordSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SecureField("Password (leave empty for no encryption)", text: $password)
                .textFieldStyle(.roundedBorder)
            SecureField("Repeat password", text: $repeatedPassword)
                .textFieldStyle(.roundedBorder)
                .disabled(password.isEmpty)
            Toggle("Also hide the file names inside the archive", isOn: $hideFileNames)
                .disabled(password.isEmpty || !format.canHideFileNames)
        }
    }

    private var formatNote: String {
        switch format {
        case .sevenZip:
            return "Smallest files. With a password: AES-256 encryption. Opens with 7-Zip, WinRAR, Keka and this app."
        case .zip:
            return "Most widely supported. With a password: AES-256 encryption, which Finder's built-in unzip cannot open; use 7-Zip, WinRAR or this app."
        case .rar:
            return "Created by RARLAB's rar program installed on this Mac. With a password: AES-256 encryption."
        }
    }

    /// What stops the archive from being created, if anything.
    private var problem: String? {
        guard !password.isEmpty else { return nil }
        if password != repeatedPassword { return "The two passwords do not match." }
        if format == .zip, !password.allSatisfy({ $0.isASCII }) {
            return "ZIP passwords can only use English letters, digits and symbols. Choose 7z for other characters."
        }
        return nil
    }

    // MARK: Actions

    private func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func addItems(_ urls: [URL]) {
        for url in urls where url.isFileURL && !items.contains(url) {
            items.append(url)
        }
    }

    private func chooseItems() {
        let panel = NSOpenPanel()
        panel.title = "Choose files and folders to add"
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        if panel.runModal() == .OK { addItems(panel.urls) }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter { $0.canLoadObject(ofClass: URL.self) }
        guard !fileProviders.isEmpty else { return false }
        for provider in fileProviders {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in addItems([url]) }
            }
        }
        return true
    }

    private func create() {
        guard let first = items.first, problem == nil else { return }
        let fileExtension = format.fileExtension

        let panel = NSSavePanel()
        panel.title = "Save the new archive"
        panel.prompt = "Create"
        panel.canCreateDirectories = true
        panel.directoryURL = first.deletingLastPathComponent()
        let baseName = items.count == 1 ? first.deletingPathExtension().lastPathComponent : "Archive"
        panel.nameFieldStringValue = "\(baseName).\(fileExtension)"
        guard panel.runModal() == .OK, var output = panel.url else { return }
        if output.pathExtension.lowercased() != fileExtension {
            output = output.appendingPathExtension(fileExtension)
        }

        let options = CreationOptions(
            format: format,
            password: password.isEmpty ? nil : password,
            hideFileNames: !password.isEmpty && hideFileNames && format.canHideFileNames
        )
        store.createArchive(items: items, output: output, options: options)
        dismiss()
    }
}
