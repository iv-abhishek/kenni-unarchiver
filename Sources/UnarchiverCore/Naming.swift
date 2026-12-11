import Foundation

/// Helpers for choosing output names.
public enum Naming {
    static let compoundExtensions = [
        ".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tar.lz", ".tar.lzma", ".tar.z",
    ]

    /// Folder name to use for an archive: "Photos.rar" -> "Photos",
    /// "backup.tar.gz" -> "backup", "Movie.part01.rar" -> "Movie".
    public static func baseName(forArchive url: URL) -> String {
        var name = url.lastPathComponent
        let lower = name.lowercased()
        if let ext = compoundExtensions.first(where: { lower.hasSuffix($0) }) {
            name = String(name.dropLast(ext.count))
        } else if !url.pathExtension.isEmpty {
            name = String(name.dropLast(url.pathExtension.count + 1))
        }
        // Multi-volume RAR sets: name.part1.rar, name.part02.rar ...
        if let range = name.range(of: #"\.part\d+$"#, options: [.regularExpression, .caseInsensitive]) {
            name.removeSubrange(range)
        }
        name = name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Extracted" : name
    }

    /// Returns `directory/name`, or `directory/name 2`, `name 3`, ... if taken.
    /// A file extension is kept: "notes.txt" -> "notes 2.txt".
    public static func uniqueURL(in directory: URL, name: String) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(name)
        guard fm.fileExists(atPath: candidate.path) else { return candidate }

        let ext = (name as NSString).pathExtension
        let stem = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        var counter = 2
        while true {
            let next = ext.isEmpty ? "\(stem) \(counter)" : "\(stem) \(counter).\(ext)"
            candidate = directory.appendingPathComponent(next)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            counter += 1
        }
    }
}
