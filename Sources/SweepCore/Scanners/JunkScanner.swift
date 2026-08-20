import Foundation

/// Caches, logs, the Trash, and launch agents pointing at binaries that no
/// longer exist.
public struct JunkScanner: Scanning {
    public let id = "junk"
    public let title = "System junk"
    public let summary = "Rebuildable caches, old logs, Trash contents, and broken launch items."

    /// Caches below this size are not worth listing — they add noise and
    /// clearing them frees nothing meaningful.
    public let minimumCacheSize: Int64

    public init(minimumCacheSize: Int64 = 10 * 1_024 * 1_024) {
        self.minimumCacheSize = minimumCacheSize
    }

    /// Caches that are not really caches. These apps park data here that is
    /// slow, expensive, or impossible to rebuild.
    private static var neverClearCaches: Set<String> {
        baseNeverClear.union(DevJunkScanner.ownedCacheNames)
    }

    private static let baseNeverClear: Set<String> = [
        "com.apple.iTunes",              // device firmware downloads
        "com.apple.appstore",
        "com.spotify.client",            // offline playback data
        "com.apple.amp.itmstransporter",
        "CloudKit",                      // re-sync can be enormous
        "com.apple.containermanagerd",
    ]

    public func scan() async -> ScanResult {
        var items: [ScanItem] = []
        var suppressed: [String] = []

        collect(&items, &suppressed, from: Environment.inHome("Library/Caches"),
                category: .cache, reason: "application cache",
                confidence: .exact, minimumSize: minimumCacheSize,
                skip: Self.neverClearCaches)

        collect(&items, &suppressed, from: Environment.inHome("Library/Logs"),
                category: .log, reason: "log data",
                confidence: .exact, minimumSize: 1_024 * 1_024, skip: [])

        collect(&items, &suppressed, from: Environment.inHome(".Trash"),
                category: .trash, reason: "already in the Trash",
                confidence: .exact, minimumSize: 0, skip: [])

        items.append(contentsOf: brokenLaunchAgents())

        return ScanResult(scannerID: id, title: title, items: items, suppressed: suppressed)
    }

    private func collect(
        _ items: inout [ScanItem], _ suppressed: inout [String],
        from directory: URL, category: ItemKind, reason: String,
        confidence: Confidence, minimumSize: Int64, skip: Set<String>
    ) {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: []) else { return }

        for entry in entries {
            let name = entry.lastPathComponent
            guard name != ".DS_Store", !skip.contains(name) else { continue }
            if let denial = Denylist.check(entry) { suppressed.append(denial.description); continue }

            let size = DiskSize.of(entry)
            guard size >= minimumSize else { continue }
            items.append(ScanItem(url: entry, category: category, confidence: confidence,
                                  reason: reason, size: size))
        }
    }

    /// Launch agents whose executable is gone. These fail on every login and
    /// are pure residue — usually from an app removed by dragging to the Trash.
    private func brokenLaunchAgents() -> [ScanItem] {
        let dir = Environment.inHome("Library/LaunchAgents")
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil, options: []) else { return [] }

        var items: [ScanItem] = []
        for entry in entries where entry.pathExtension == "plist" {
            guard let data = try? Data(contentsOf: entry),
                  let plist = try? PropertyListSerialization.propertyList(from: data, format: nil)
                      as? [String: Any] else { continue }

            let program = (plist["Program"] as? String)
                ?? (plist["ProgramArguments"] as? [String])?.first
            guard let program, program.hasPrefix("/") else { continue }
            guard !FileManager.default.fileExists(atPath: program) else { continue }
            guard Denylist.check(entry) == nil else { continue }

            items.append(ScanItem(
                url: entry, category: .launchItem, confidence: .exact,
                reason: "launches a missing binary at \(program)",
                size: DiskSize.of(entry), requiresRoot: false
            ))
        }
        return items
    }
}
