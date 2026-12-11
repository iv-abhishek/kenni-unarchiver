import Foundation

/// Carries the macOS "downloaded from the internet" mark from an archive over
/// to the files extracted from it. Without this, an app inside a downloaded
/// archive would skip the Gatekeeper check.
enum Quarantine {
    private static let attribute = "com.apple.quarantine"

    static func value(of url: URL) -> [UInt8]? {
        #if canImport(Darwin)
        let size = getxattr(url.path, attribute, nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        let read = getxattr(url.path, attribute, &buffer, size, 0, 0)
        guard read > 0 else { return nil }
        return Array(buffer.prefix(read))
        #else
        return nil
        #endif
    }

    static func apply(_ value: [UInt8], under root: URL) {
        #if canImport(Darwin)
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
        for case let item as URL in walker {
            _ = setxattr(item.path, attribute, value, value.count, 0, XATTR_NOFOLLOW)
        }
        #endif
    }
}
