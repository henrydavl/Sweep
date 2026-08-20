import Foundation

/// Finds every file belonging to one installed application.
public struct UninstallScanner: Scanning {
    public let id = "uninstall"
    public var title: String { "Uninstall \(app.name)" }
    public var summary: String {
        "The app bundle plus everything it left across ~/Library and /Library."
    }

    public let app: InstalledApp
    /// Extra display names to try, for apps whose folders do not match their
    /// bundle name.
    public let extraNames: [String]

    public init(app: InstalledApp, extraNames: [String] = []) {
        self.app = app
        self.extraNames = extraNames
    }

    public func scan() async -> ScanResult {
        let target = MatchTarget(
            bundleID: app.bundleID,
            names: [app.name] + extraNames,
            teamID: app.teamIdentifier(),
            helperLabels: app.helperLabels
        )

        var items: [ScanItem] = []
        var suppressed: [String] = []

        // The bundle itself. Always exact — there is nothing to infer.
        if Denylist.check(app.url) == nil {
            items.append(ScanItem(
                url: app.url,
                category: .application,
                confidence: .exact,
                reason: "the application bundle"
            ))
        }

        for location in LeftoverLocations.all {
            let found = LeftoverMatcher.scan(location: location, target: target)
            items.append(contentsOf: found.items)
            suppressed.append(contentsOf: found.suppressed)
        }

        items.append(contentsOf: installerReceipts(for: target))

        // A location can nest inside another (ByHost inside Preferences), so
        // drop any item already covered by an ancestor that is also being removed.
        items = deduplicate(items)

        return ScanResult(scannerID: id, title: title, items: sized(items), suppressed: suppressed)
    }

    /// Package receipts under /var/db/receipts. Reported for completeness —
    /// they are tiny, root-owned, and cleared with `pkgutil --forget`.
    private func installerReceipts(for target: MatchTarget) -> [ScanItem] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/pkgutil")
        p.arguments = ["--pkgs"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()

        return String(decoding: data, as: UTF8.self)
            .split(separator: "\n")
            .map(String.init)
            .filter { $0 == target.bundleID || $0.hasPrefix(target.bundleID + ".") }
            .map { pkg in
                ScanItem(
                    url: URL(fileURLWithPath: "/var/db/receipts/\(pkg).plist"),
                    category: .receipt,
                    confidence: .exact,
                    reason: "installer receipt · sudo pkgutil --forget \(pkg)",
                    size: 0,
                    requiresRoot: true
                )
            }
    }

    private func deduplicate(_ items: [ScanItem]) -> [ScanItem] {
        let sorted = items.sorted { $0.url.path.count < $1.url.path.count }
        var kept: [ScanItem] = []
        for item in sorted {
            let covered = kept.contains { item.url.path.hasPrefix($0.url.path + "/") }
            if !covered { kept.append(item) }
        }
        return kept.sorted { $0.url.path < $1.url.path }
    }
}
