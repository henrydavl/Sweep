import Foundation

public enum Environment {

    public static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    public static func inHome(_ path: String) -> URL { home.appending(path: path) }

    /// Whether this process has Full Disk Access.
    ///
    /// There is no API for this, so we probe `TCC.db` — a file present on every
    /// Mac that only a full-disk-authorised process can read.
    ///
    /// The probe must actually read bytes. Two weaker probes both report false
    /// positives: listing the containing directory can return an empty array
    /// instead of an error, and `open()` on the database succeeds even when the
    /// process is unauthorised — the denial only surfaces on the first read.
    public static var hasFullDiskAccess: Bool {
        let db = inHome("Library/Application Support/com.apple.TCC/TCC.db")
        if FileManager.default.fileExists(atPath: db.path) {
            guard let handle = try? FileHandle(forReadingFrom: db) else { return false }
            defer { try? handle.close() }
            let bytes = try? handle.read(upToCount: 16)
            return (bytes?.isEmpty == false)
        }
        // No TCC.db is unusual. Fall back to container visibility: every Mac
        // has sandboxed apps, so an empty listing means the view is filtered.
        let containers = inHome("Library/Containers")
        let entries = try? FileManager.default.contentsOfDirectory(atPath: containers.path)
        return (entries?.isEmpty == false)
    }

    /// Deep link to the Full Disk Access pane so onboarding can hand the user
    /// straight to the switch instead of describing where it lives.
    public static let fullDiskAccessSettingsURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!

    public static var isRoot: Bool { getuid() == 0 }
}
