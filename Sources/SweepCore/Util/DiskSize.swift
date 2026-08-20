import Foundation

public enum DiskSize {

    /// Bytes actually occupied on disk by a file or directory tree.
    ///
    /// Uses allocated size rather than logical size so sparse files and
    /// compressed APFS content report what freeing them would really recover.
    /// Symlinks are counted as links, never followed — following them would
    /// both double-count and wander outside the tree being measured.
    public static func of(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }

        if values.isSymbolicLink == true { return 0 }
        if values.isRegularFile == true {
            return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }

        var total: Int64 = 0
        let fm = FileManager.default
        guard let walker = fm.enumerator(
            at: url,
            includingPropertiesForKeys: Array(keys),
            options: [],                                    // hidden files count too
            errorHandler: { _, _ in true }                               // unreadable ≠ fatal
        ) else { return 0 }

        for case let child as URL in walker {
            guard let v = try? child.resourceValues(forKeys: keys),
                  v.isSymbolicLink != true, v.isRegularFile == true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }

    public static func format(_ bytes: Int64) -> String {
        guard bytes >= 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
