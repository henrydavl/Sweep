import Foundation

public enum RemovalMode: String, Sendable, Codable {
    /// Move to Trash. Recoverable. The default for everything.
    case trash
    /// Permanent unlink. Only ever allowed for categories that cannot hold
    /// user data (see `ItemKind.holdsUserData`) and only when explicitly opted in.
    case permanent
}

public struct RemovalOutcome: Sendable, Codable {
    public let path: String
    public let category: ItemKind
    public let bytes: Int64
    public let mode: RemovalMode
    /// Where it went, when trashed — lets the UI offer "Put Back".
    public let trashedTo: String?
    public let error: String?

    public var succeeded: Bool { error == nil }
}

public struct RemovalReport: Sendable, Codable {
    public var outcomes: [RemovalOutcome]
    public var refused: [String]
    public let startedAt: Date
    public let finishedAt: Date

    public var freedBytes: Int64 {
        outcomes.filter(\.succeeded).reduce(0) { $0 + max(0, $1.bytes) }
    }
    public var failures: [RemovalOutcome] { outcomes.filter { !$0.succeeded } }
}

/// Performs removals, and writes a manifest of every one of them before
/// touching the disk.
public struct Remover: Sendable {

    /// Where the undo log lives. Written *before* removal, so a crash mid-run
    /// still leaves a record of what was about to go.
    public static var manifestDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/Sweep/Manifests")
    }

    public init() {}

    public func remove(
        _ items: [ScanItem],
        mode: RemovalMode = .trash,
        dryRun: Bool = false
    ) throws -> RemovalReport {
        let started = Date()
        var outcomes: [RemovalOutcome] = []
        var refused: [String] = []

        // Independent re-validation. Scanners already filter, but a scanner bug
        // must not be able to reach the filesystem.
        var approved: [ScanItem] = []
        for item in items {
            if let denial = Denylist.check(item.url) {
                refused.append(denial.description)
                continue
            }
            if item.requiresRoot {
                refused.append("\(item.url.path) — needs root, not removable by this process")
                continue
            }
            if mode == .permanent && item.category.holdsUserData {
                refused.append("\(item.url.path) — permanent delete not allowed for \(item.category.title)")
                continue
            }
            approved.append(item)
        }

        if !dryRun, !approved.isEmpty {
            try writeManifest(approved, mode: mode, at: started)
        }

        let fm = FileManager.default
        for item in approved {
            guard fm.fileExists(atPath: item.url.path) else {
                outcomes.append(.init(path: item.url.path, category: item.category, bytes: 0,
                                      mode: mode, trashedTo: nil, error: "no longer exists"))
                continue
            }
            if dryRun {
                outcomes.append(.init(path: item.url.path, category: item.category, bytes: item.size,
                                      mode: mode, trashedTo: nil, error: nil))
                continue
            }
            do {
                var destination: String?
                switch mode {
                case .trash:
                    var resulting: NSURL?
                    try fm.trashItem(at: item.url, resultingItemURL: &resulting)
                    destination = (resulting as URL?)?.path
                case .permanent:
                    try fm.removeItem(at: item.url)
                }
                outcomes.append(.init(path: item.url.path, category: item.category, bytes: item.size,
                                      mode: mode, trashedTo: destination, error: nil))
            } catch {
                outcomes.append(.init(path: item.url.path, category: item.category, bytes: item.size,
                                      mode: mode, trashedTo: nil,
                                      error: (error as NSError).localizedDescription))
            }
        }

        return RemovalReport(outcomes: outcomes, refused: refused,
                             startedAt: started, finishedAt: Date())
    }

    private func writeManifest(_ items: [ScanItem], mode: RemovalMode, at date: Date) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: Self.manifestDirectory, withIntermediateDirectories: true)

        let stamp = Self.timestamp(date)
        // A short random suffix keeps two runs inside the same second from
        // overwriting each other's record.
        let unique = UUID().uuidString.prefix(6)
        let url = Self.manifestDirectory.appending(path: "sweep-\(stamp)-\(unique).json")

        struct Manifest: Codable {
            let date: Date
            let mode: RemovalMode
            let items: [ScanItem]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(Manifest(date: date, mode: mode, items: items)).write(to: url)
    }
    /// Colon-free, sortable timestamp for manifest filenames. Built from
    /// calendar components rather than a shared formatter, which under Swift 6
    /// strict concurrency would need actor isolation for no benefit.
    private static func timestamp(_ date: Date) -> String {
        let c = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d%02d%02d-%02d%02d%02d",
                      c.year ?? 0, c.month ?? 0, c.day ?? 0,
                      c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}
