import XCTest
@testable import UnarchiverCore

final class UnarchiverCoreTests: XCTestCase {
    private var workDir: URL!

    /// The 7-Zip helper fetched by scripts/fetch-7zz.sh, if it is there.
    override class func setUp() {
        super.setUp()
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let vendored = root.appendingPathComponent("Vendor/7zz")
        if FileManager.default.isExecutableFile(atPath: vendored.path) {
            Tools.sevenZipOverride = vendored
        }
    }

    private var hasSevenZip: Bool { Tools.sevenZip() != nil }

    private func requireSevenZip() throws {
        try XCTSkipUnless(hasSevenZip, "7-Zip helper not found; run scripts/fetch-7zz.sh")
    }

    override func setUpWithError() throws {
        workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("kenni-unarchiver-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: workDir)
    }

    // MARK: Naming

    func testBaseNames() {
        func base(_ name: String) -> String { Naming.baseName(forArchive: URL(fileURLWithPath: "/tmp/\(name)")) }
        XCTAssertEqual(base("Photos.rar"), "Photos")
        XCTAssertEqual(base("backup.tar.gz"), "backup")
        XCTAssertEqual(base("Movie.part01.rar"), "Movie")
        XCTAssertEqual(base("Movie.PART2.RAR"), "Movie")
        XCTAssertEqual(base("my.report.v2.zip"), "my.report.v2")
    }

    func testUniqueNames() throws {
        let fm = FileManager.default
        XCTAssertEqual(Naming.uniqueURL(in: workDir, name: "Data").lastPathComponent, "Data")
        try fm.createDirectory(at: workDir.appendingPathComponent("Data"), withIntermediateDirectories: false)
        XCTAssertEqual(Naming.uniqueURL(in: workDir, name: "Data").lastPathComponent, "Data 2")
        _ = fm.createFile(atPath: workDir.appendingPathComponent("notes.txt").path, contents: Data())
        XCTAssertEqual(Naming.uniqueURL(in: workDir, name: "notes.txt").lastPathComponent, "notes 2.txt")
    }

    // MARK: Extraction

    /// Builds a zip with /usr/bin/zip from `files` (relative path -> text).
    private func makeZip(named name: String, files: [String: String], password: String? = nil) throws -> URL {
        let source = workDir.appendingPathComponent("src-\(UUID().uuidString)")
        for (path, text) in files {
            let url = source.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        let archive = workDir.appendingPathComponent(name)
        let zip = Process()
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.currentDirectoryURL = source
        zip.arguments = ["-q", "-r"] + (password.map { ["-P", $0] } ?? []) + [archive.path, "."]
        try zip.run()
        zip.waitUntilExit()
        XCTAssertEqual(zip.terminationStatus, 0)
        return archive
    }

    func testSeveralItemsGoIntoFolderNamedAfterArchive() throws {
        let archive = try makeZip(named: "Bundle.zip", files: ["a.txt": "alpha", "sub/b.txt": "beta", "हिंदी.txt": "नमस्ते"])
        let result = try Extraction().run(archive: archive)
        XCTAssertEqual(result.output.lastPathComponent, "Bundle")
        XCTAssertEqual(try String(contentsOf: result.output.appendingPathComponent("a.txt"), encoding: .utf8), "alpha")
        XCTAssertEqual(try String(contentsOf: result.output.appendingPathComponent("sub/b.txt"), encoding: .utf8), "beta")
        XCTAssertEqual(try String(contentsOf: result.output.appendingPathComponent("हिंदी.txt"), encoding: .utf8), "नमस्ते")
    }

    func testSingleItemIsNotWrappedInExtraFolder() throws {
        let archive = try makeZip(named: "Single.zip", files: ["only.txt": "one"])
        let result = try Extraction().run(archive: archive)
        XCTAssertEqual(result.output.lastPathComponent, "only.txt")
        XCTAssertEqual(try String(contentsOf: result.output, encoding: .utf8), "one")
    }

    func testNeverOverwrites() throws {
        let archive = try makeZip(named: "Twice.zip", files: ["a.txt": "1", "b.txt": "2"])
        let first = try Extraction().run(archive: archive)
        let second = try Extraction().run(archive: archive)
        XCTAssertEqual(first.output.lastPathComponent, "Twice")
        XCTAssertEqual(second.output.lastPathComponent, "Twice 2")
    }

    func testCustomDestinationAndNoLeftovers() throws {
        let archive = try makeZip(named: "Dest.zip", files: ["a.txt": "1", "b.txt": "2"])
        let destination = workDir.appendingPathComponent("out")
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        let result = try Extraction().run(archive: archive, destinationParent: destination)
        XCTAssertEqual(result.output.deletingLastPathComponent().lastPathComponent, "out")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: destination.path), ["Dest"])
    }

    func testNotAnArchiveFailsCleanly() throws {
        let bogus = workDir.appendingPathComponent("bogus.rar")
        try "this is not a rar file".write(to: bogus, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try Extraction().run(archive: bogus)) { error in
            guard case ExtractionError.failed = error else { return XCTFail("unexpected error: \(error)") }
        }
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: workDir.path).filter { $0.hasPrefix(".kenni") }
        XCTAssertTrue(leftovers.isEmpty)
    }

    func testPasswordProtectedZip() throws {
        let archive = try makeZip(named: "Locked.zip", files: ["secret.txt": "hidden", "other.txt": "x"], password: "open-sesame")
        XCTAssertThrowsError(try Extraction().run(archive: archive)) { error in
            XCTAssertEqual(error as? ExtractionError, .passwordRequired)
        }
        let result = try Extraction().run(archive: archive, password: "open-sesame")
        XCTAssertEqual(try String(contentsOf: result.output.appendingPathComponent("secret.txt"), encoding: .utf8), "hidden")
    }

    // MARK: Real RAR / 7z samples (from the libarchive test suite)

    /// Copies a bundled sample into the temp folder so output lands there too.
    private func fixture(_ name: String) throws -> URL {
        let source = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures/\(name)", withExtension: nil))
        let copy = workDir.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: copy)
        return copy
    }

    private func allFiles(under url: URL) -> [String] {
        var isDirectory: ObjCBool = false
        _ = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        guard isDirectory.boolValue else { return [url.lastPathComponent] }
        return (FileManager.default.subpaths(atPath: url.path) ?? []).sorted()
    }

    func testRar4() throws {
        let result = try Extraction().run(archive: try fixture("rar4.rar"))
        XCTAssertTrue(allFiles(under: result.output).contains("test.txt"), "\(allFiles(under: result.output))")
    }

    func testRar5Stored() throws {
        let result = try Extraction().run(archive: try fixture("rar5-stored.rar"))
        XCTAssertFalse(allFiles(under: result.output).isEmpty)
    }

    func testRar5Compressed() throws {
        let result = try Extraction().run(archive: try fixture("rar5-compressed.rar"))
        XCTAssertFalse(allFiles(under: result.output).isEmpty)
    }

    func testSevenZip() throws {
        let result = try Extraction().run(archive: try fixture("sample.7z"))
        XCTAssertFalse(allFiles(under: result.output).isEmpty)
    }

    private func leftovers() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: workDir.path).filter { !$0.hasSuffix(".rar") && !$0.hasSuffix(".7z") && !$0.hasSuffix(".tar") }
    }

    /// Without a password these must fail cleanly: with the 7-Zip helper the
    /// app can tell that a password is needed, without it only that it failed.
    func testEncryptedArchivesWithoutPassword() throws {
        for name in ["rar4-encrypted-header.rar", "encrypted.7z", "rar4-encrypted.rar", "rar5-encrypted.rar",
                     "enc-header.rar", "enc-data.rar"] {
            XCTAssertThrowsError(try Extraction().run(archive: try fixture(name)), name) { error in
                if hasSevenZip {
                    XCTAssertEqual(error as? ExtractionError, .passwordRequired, name)
                } else {
                    switch error as? ExtractionError {
                    case .encryptionUnsupported, .failed: break
                    default: XCTFail("\(name): \(error)")
                    }
                }
            }
        }
        XCTAssertEqual(try leftovers(), [])
    }

    func testEncryptedRarWithPassword() throws {
        try requireSevenZip()
        // Both made with RARLAB's rar, password "kenni-test": one hides file names too.
        for name in ["enc-header.rar", "enc-data.rar"] {
            let archive = try fixture(name)
            XCTAssertThrowsError(try Extraction().run(archive: archive, password: "not-it"), name) { error in
                XCTAssertEqual(error as? ExtractionError, .wrongPassword, name)
            }
            let result = try Extraction().run(archive: archive, password: "kenni-test")
            XCTAssertEqual(try String(contentsOf: result.output.appendingPathComponent("a.txt"), encoding: .utf8), "alpha")
            XCTAssertEqual(try String(contentsOf: result.output.appendingPathComponent("docs/b.txt"), encoding: .utf8), "beta")
        }
    }

    // MARK: Creating archives

    /// A folder with a few files to pack.
    private func makeSource() throws -> [URL] {
        let source = workDir.appendingPathComponent("to-pack")
        let files = ["report.txt": "quarterly", "data/values.csv": "1,2,3", "data/हिंदी.txt": "नमस्ते"]
        for (path, text) in files {
            let url = source.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        return [source.appendingPathComponent("report.txt"), source.appendingPathComponent("data")]
    }

    private func assertRoundTrip(_ archive: URL, password: String?) throws {
        let out = workDir.appendingPathComponent("unpacked-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: false)
        let result = try Extraction().run(archive: archive, destinationParent: out, password: password)
        XCTAssertEqual(try String(contentsOf: result.output.appendingPathComponent("report.txt"), encoding: .utf8), "quarterly")
        XCTAssertEqual(try String(contentsOf: result.output.appendingPathComponent("data/values.csv"), encoding: .utf8), "1,2,3")
        XCTAssertEqual(try String(contentsOf: result.output.appendingPathComponent("data/हिंदी.txt"), encoding: .utf8), "नमस्ते")
    }

    func testCreatePlainArchives() throws {
        try requireSevenZip()
        for format in [ArchiveFormat.sevenZip, .zip] {
            let output = workDir.appendingPathComponent("plain.\(format.fileExtension)")
            let made = try ArchiveCreation().run(items: try makeSource(), output: output, options: CreationOptions(format: format))
            XCTAssertEqual(made, output)
            try assertRoundTrip(output, password: nil)
        }
    }

    func testCreateEncryptedArchives() throws {
        try requireSevenZip()
        let cases: [(ArchiveFormat, Bool, String)] = [
            (.sevenZip, true, "pässword 123 पासवर्ड"), (.sevenZip, false, "pässword 123"), (.zip, false, "Zip pass! 123"),
        ]
        for (format, hideNames, password) in cases {
            let output = workDir.appendingPathComponent("locked-\(hideNames).\(format.fileExtension)")
            let options = CreationOptions(format: format, password: password, hideFileNames: hideNames)
            _ = try ArchiveCreation().run(items: try makeSource(), output: output, options: options)

            XCTAssertThrowsError(try Extraction().run(archive: output), "\(format) no password") { error in
                XCTAssertEqual(error as? ExtractionError, .passwordRequired)
            }
            XCTAssertThrowsError(try Extraction().run(archive: output, password: "wrong"), "\(format) wrong password") { error in
                XCTAssertEqual(error as? ExtractionError, .wrongPassword)
            }
            try assertRoundTrip(output, password: password)
        }
    }

    func testCreateReplacesExistingFileOnlyOnSuccess() throws {
        try requireSevenZip()
        let output = workDir.appendingPathComponent("existing.7z")
        try "old contents".write(to: output, atomically: true, encoding: .utf8)
        _ = try ArchiveCreation().run(items: try makeSource(), output: output, options: CreationOptions(format: .sevenZip))
        try assertRoundTrip(output, password: nil)
        let temporaries = try FileManager.default.contentsOfDirectory(atPath: workDir.path).filter { $0.hasPrefix(".kenni-new") }
        XCTAssertEqual(temporaries, [])
    }

    func testCreateRejectsBadInput() throws {
        let output = workDir.appendingPathComponent("nothing.7z")
        let missing = workDir.appendingPathComponent("does-not-exist.txt")
        XCTAssertThrowsError(try ArchiveCreation().run(items: [missing], output: output, options: CreationOptions(format: .sevenZip))) { error in
            XCTAssertEqual(error as? CreationError, .nothingToAdd)
        }
        let options = CreationOptions(format: .sevenZip, password: "two\nlines")
        XCTAssertThrowsError(try ArchiveCreation().run(items: try makeSource(), output: output, options: options)) { error in
            guard case CreationError.invalidPassword = error else { return XCTFail("\(error)") }
        }
        let zipOptions = CreationOptions(format: .zip, password: "pässword")
        XCTAssertThrowsError(try ArchiveCreation().run(items: try makeSource(), output: output, options: zipOptions)) { error in
            guard case CreationError.invalidPassword = error else { return XCTFail("\(error)") }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testCancelCreationBeforeStart() throws {
        try requireSevenZip()
        let creation = ArchiveCreation()
        creation.cancel()
        let output = workDir.appendingPathComponent("cancelled.7z")
        XCTAssertThrowsError(try creation.run(items: try makeSource(), output: output, options: CreationOptions(format: .sevenZip))) { error in
            XCTAssertEqual(error as? CreationError, .cancelled)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    /// Runs only on Macs where RARLAB's own rar program is installed.
    func testCreateRarWhenRarIsInstalled() throws {
        try XCTSkipUnless(Tools.rar() != nil, "RARLAB's rar is not installed")
        let plain = workDir.appendingPathComponent("plain.rar")
        _ = try ArchiveCreation().run(items: try makeSource(), output: plain, options: CreationOptions(format: .rar))
        try assertRoundTrip(plain, password: nil)

        try requireSevenZip()
        for hideNames in [true, false] {
            let output = workDir.appendingPathComponent("locked-\(hideNames).rar")
            let options = CreationOptions(format: .rar, password: "rar pass 1", hideFileNames: hideNames)
            _ = try ArchiveCreation().run(items: try makeSource(), output: output, options: options)
            XCTAssertThrowsError(try Extraction().run(archive: output)) { error in
                XCTAssertEqual(error as? ExtractionError, .passwordRequired)
            }
            try assertRoundTrip(output, password: "rar pass 1")
        }
    }

    func testPathTraversalEntryCannotEscape() throws {
        // traversal.tar holds "ok.txt" and "../escaped.txt".
        let archive = try fixture("traversal.tar")
        _ = try? Extraction().run(archive: archive)
        var escaped: [String] = []
        if let walker = FileManager.default.enumerator(atPath: workDir.deletingLastPathComponent().path) {
            walker.skipDescendants()
            for case let name as String in walker where name == "escaped.txt" { escaped.append(name) }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: workDir.appendingPathComponent("escaped.txt").path))
        XCTAssertEqual(escaped, [])
    }

    /// evil.zip holds "../escaped-kenni-test.txt", a symlink "link" -> ".." and
    /// "link/through-link-kenni-test.txt". Whichever engine handles it, nothing
    /// may land outside the extraction folder.
    func testZipCannotEscapeThroughDotDotOrSymlink() throws {
        let archive = try fixture("evil.zip")
        _ = try? Extraction().run(archive: archive)
        for folder in [workDir!, workDir.deletingLastPathComponent()] {
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            XCTAssertFalse(names.contains("escaped-kenni-test.txt"), folder.path)
            XCTAssertFalse(names.contains("through-link-kenni-test.txt"), folder.path)
        }
    }

    func testCancelBeforeStart() throws {
        let archive = try makeZip(named: "Cancel.zip", files: ["a.txt": "1"])
        let extraction = Extraction()
        extraction.cancel()
        XCTAssertThrowsError(try extraction.run(archive: archive)) { error in
            XCTAssertEqual(error as? ExtractionError, .cancelled)
        }
    }

    func testProgressReachesOne() throws {
        let archive = try makeZip(named: "Progress.zip", files: ["a.txt": "1", "b.txt": "2", "c.txt": "3"])
        let last = LastValue()
        _ = try Extraction().run(archive: archive) { fraction, _ in last.set(fraction) }
        XCTAssertEqual(last.get(), 1.0)
    }
}

private final class LastValue: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Double?
    func set(_ new: Double?) { lock.lock(); value = new; lock.unlock() }
    func get() -> Double? { lock.lock(); defer { lock.unlock() }; return value }
}
