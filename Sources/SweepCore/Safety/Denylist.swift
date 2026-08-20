import Foundation

/// The last line of defence between a buggy scanner and someone's data.
///
/// Every path passes through here twice: once when a scanner tries to emit it,
/// and again inside `Remover` immediately before deletion. The second check is
/// deliberate redundancy — a scanner that forgets to filter still cannot delete
/// anything dangerous, because removal re-checks independently.
public enum Denylist {

    public struct Denial: Sendable, Error, CustomStringConvertible {
        public let path: String
        public let rule: String
        public var description: String { "refused \(path) — \(rule)" }
    }

    private static var home: String {
        FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
    }

    /// Irreplaceable data. Nothing under these paths is ever removable, no
    /// matter how confidently a scanner matched it.
    private static var protectedPrefixes: [String] {
        let h = home
        return [
            // Credentials and identity
            "\(h)/Library/Keychains",
            "\(h)/Library/Accounts",
            "\(h)/Library/IdentityServices",
            "\(h)/Library/Application Support/com.apple.TCC",
            // Cloud-synced roots — deleting here deletes from the cloud too
            "\(h)/Library/Mobile Documents",
            "\(h)/Library/CloudStorage",
            // Irreplaceable local stores
            "\(h)/Library/Application Support/MobileSync",   // iOS device backups
            "\(h)/Library/Autosave Information",             // unsaved documents
            "\(h)/Library/Mail",
            "\(h)/Library/Messages",
            "\(h)/Library/Calendars",
            "\(h)/Library/Photos",
            "\(h)/Library/Safari",
            "\(h)/Library/Application Support/AddressBook",
            "\(h)/Library/Group Containers/group.com.apple.notes",
            "\(h)/Library/Containers/com.apple.Notes",
            "\(h)/Library/Application Support/Knowledge",
            // User documents
            "\(h)/Documents", "\(h)/Desktop", "\(h)/Downloads",
            "\(h)/Pictures", "\(h)/Movies", "\(h)/Music",
            "\(h)/.ssh", "\(h)/.gnupg", "\(h)/.aws", "\(h)/.config",
            // Developer state that is expensive or impossible to rebuild
            "\(h)/Library/Developer/CoreSimulator/Devices",  // simulator app data
            "\(h)/Library/Developer/Xcode/UserData",         // snippets, breakpoints, keybindings
            "\(h)/Library/MobileDevice",                     // provisioning profiles
            // System / SIP
            "/System", "/usr/bin", "/usr/lib", "/usr/sbin", "/bin", "/sbin",
            "/Library/Apple", "/private/var/db",
        ]
    }

    /// Directories that may be *cleaned inside* but must never themselves be
    /// removed. A scanner emitting one of these means it has a bug.
    private static var protectedExact: Set<String> {
        let h = home
        var set: Set<String> = [h, "/", "/Applications", "/Library", "/Users", "/private", "/var", "/tmp"]
        for name in ["Library", "Applications", ".Trash"] { set.insert("\(h)/\(name)") }
        for name in [
            "Caches", "Application Support", "Preferences", "Containers",
            "Group Containers", "Logs", "WebKit", "HTTPStorages", "Cookies",
            "Application Scripts", "LaunchAgents", "Saved Application State",
            "Developer", "Fonts", "Services", "Metadata",
        ] { set.insert("\(h)/Library/\(name)") }
        set.insert("\(h)/Library/Developer/Xcode")
        set.insert("\(h)/Library/Developer/CoreSimulator")
        return set
    }

    /// Apple's own preference domains. An uninstaller has no business touching
    /// these, and a fuzzy name match on "Safari" or "Mail" easily could.
    private static let protectedBundlePrefixes = [
        "com.apple.",
        "group.com.apple.",
        "systemgroup.com.apple.",
    ]

    /// Returns `nil` when the path is safe to remove, or a `Denial` explaining
    /// which rule blocked it.
    ///
    /// Symlinks are resolved first and *both* the literal and resolved paths are
    /// checked, so a symlink inside a cache directory cannot be used to reach
    /// protected data.
    public static func check(_ url: URL) -> Denial? {
        let literal = url.standardizedFileURL.path
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path

        for path in Set([literal, resolved]) {
            if let denial = evaluate(path, original: literal) { return denial }
        }
        return nil
    }

    private static func evaluate(_ path: String, original: String) -> Denial? {
        if path.isEmpty || path == "/" {
            return Denial(path: original, rule: "filesystem root")
        }
        if protectedExact.contains(path) {
            return Denial(path: original, rule: "container directory, may be cleaned inside but never removed")
        }
        for prefix in protectedPrefixes where path == prefix || path.hasPrefix(prefix + "/") {
            return Denial(path: original, rule: "protected location \(prefix)")
        }

        let name = (path as NSString).lastPathComponent
        for prefix in protectedBundlePrefixes where name.hasPrefix(prefix) {
            // Apple caches and saved state are still fair game; anything that
            // could hold settings or data is not.
            if !path.contains("/Caches/") && !path.contains("/Saved Application State/") {
                return Denial(path: original, rule: "Apple system domain \(name)")
            }
        }

        // Structural guard: refuse anything shallower than ~/Library/<dir>/<item>.
        // A scanner that emits "~/Library/Caches" gets caught here even if the
        // exact-name list above ever falls out of date.
        if path.hasPrefix(home + "/Library/") {
            let depth = path.dropFirst(home.count + "/Library/".count).split(separator: "/").count
            if depth < 2 {
                return Denial(path: original, rule: "too shallow inside ~/Library (depth \(depth))")
            }
        }
        return nil
    }

    /// True when the path is inside the user's home directory.
    public static func isInHome(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(home + "/")
    }
}
