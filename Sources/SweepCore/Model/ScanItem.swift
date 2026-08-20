import Foundation

/// How sure we are that a path really belongs to the thing we are cleaning.
///
/// This drives the UI: only `.exact` items are ever pre-selected. Everything
/// else requires the user to tick it deliberately.
public enum Confidence: Int, Sendable, Comparable, Codable, CaseIterable {
    /// Matched a bundle identifier exactly, or lives in a location that is by
    /// definition owned by one app (a container, a preferences plist).
    case exact = 3
    /// Strong structural evidence but not an identifier match — a team-prefixed
    /// group container, a helper tool declared in the app's Info.plist.
    case likely = 2
    /// Name-similarity only. Frequently wrong. Never pre-selected, always shown
    /// with the reason so the user can judge.
    case fuzzy = 1

    public static func < (a: Confidence, b: Confidence) -> Bool { a.rawValue < b.rawValue }

    public var label: String {
        switch self {
        case .exact: "exact"
        case .likely: "likely"
        case .fuzzy: "fuzzy"
        }
    }
}

public enum ItemKind: String, Sendable, Codable, CaseIterable {
    case application        // the .app bundle itself
    case supportData        // Application Support, Group Containers, Containers
    case cache
    case preferences
    case log
    case launchItem         // LaunchAgents / LaunchDaemons / login items
    case savedState
    case webData            // WebKit, HTTPStorages, Cookies
    case receipt            // pkgutil receipts
    case developerJunk      // DerivedData, DeviceSupport, module caches
    case trash

    public var title: String {
        switch self {
        case .application: "Application"
        case .supportData: "Support Data"
        case .cache: "Cache"
        case .preferences: "Preferences"
        case .log: "Logs"
        case .launchItem: "Launch Item"
        case .savedState: "Saved State"
        case .webData: "Web Data"
        case .receipt: "Installer Receipt"
        case .developerJunk: "Developer Junk"
        case .trash: "Trash"
        }
    }

    /// Categories that hold data the user may actually care about losing.
    /// Used to decide whether hard-delete is even offered.
    public var holdsUserData: Bool {
        switch self {
        case .supportData, .preferences, .webData: true
        default: false
        }
    }
}

public struct ScanItem: Sendable, Identifiable, Hashable, Codable {
    public var id: String { url.path }

    public let url: URL
    public let category: ItemKind
    public let confidence: Confidence
    /// Human-readable justification, e.g. "bundle id com.foo.Bar".
    /// Always shown in the UI — the user should never have to guess why a
    /// path was matched.
    public let reason: String
    /// Bytes on disk. -1 until `sized()` has run.
    public var size: Int64
    /// True when removal needs root (anything under /Library or /var).
    public let requiresRoot: Bool

    public init(
        url: URL,
        category: ItemKind,
        confidence: Confidence,
        reason: String,
        size: Int64 = -1,
        requiresRoot: Bool? = nil
    ) {
        self.url = url.standardizedFileURL
        self.category = category
        self.confidence = confidence
        self.reason = reason
        self.size = size
        self.requiresRoot = requiresRoot ?? Self.pathNeedsRoot(url.path)
    }

    /// Whether removal needs elevation.
    ///
    /// Asks the filesystem rather than inferring from the path: /Applications is
    /// group-writable by admin users, so most apps there are removable without
    /// root, while /Library/LaunchDaemons is not. Guessing from the prefix gets
    /// both wrong.
    static func pathNeedsRoot(_ path: String) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { return false }
        return !fm.isDeletableFile(atPath: path)
    }

    public var displayName: String { url.lastPathComponent }
}

public struct ScanResult: Sendable, Codable {
    public let scannerID: String
    public let title: String
    public var items: [ScanItem]
    /// Paths the scanner matched but refused to emit because the denylist
    /// caught them. Surfaced so the guard is auditable rather than invisible.
    public var suppressed: [String]

    public init(scannerID: String, title: String, items: [ScanItem], suppressed: [String] = []) {
        self.scannerID = scannerID
        self.title = title
        self.items = items
        self.suppressed = suppressed
    }

    public var totalSize: Int64 { items.reduce(0) { $0 + max(0, $1.size) } }
}
