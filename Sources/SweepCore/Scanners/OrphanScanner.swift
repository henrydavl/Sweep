import Foundation

/// Finds data left behind by apps that are already gone — the pile that builds
/// up when people uninstall by dragging to the Trash.
///
/// Deliberately limited to entries named like bundle identifiers. Freeform
/// folders (`~/Library/Application Support/MyThing`) are skipped entirely:
/// there is no reliable way to tell an abandoned one from a live one, and
/// guessing wrong here costs the user real data.
public struct OrphanScanner: Scanning {
    public let id = "orphans"
    public let title = "Leftovers from removed apps"
    public let summary = "Identifier-named data in ~/Library with no matching installed app."

    /// Entries younger than this are skipped — recent writes usually mean
    /// something is still using them, app bundle or not.
    public let minimumAge: TimeInterval

    public init(minimumAgeInDays days: Double = 30) {
        self.minimumAge = days * 86_400
    }

    private static let identifierLocations: [(path: String, category: ItemKind, suffix: String?)] = [
        ("Library/Containers",              .supportData, nil),
        ("Library/Application Scripts",     .supportData, nil),
        ("Library/HTTPStorages",            .webData,     nil),
        ("Library/WebKit",                  .webData,     nil),
        ("Library/Caches",                  .cache,       nil),
        ("Library/Saved Application State", .savedState,  ".savedState"),
        ("Library/Preferences",             .preferences, ".plist"),
        ("Library/Cookies",                 .webData,     ".binarycookies"),
        ("Library/Application Support",     .supportData, nil),
    ]

    public func scan() async -> ScanResult {
        let installed = AppInventory.installedBundleIDs()
        let live = liveLaunchdLabels()
        var items: [ScanItem] = []
        var suppressed: [String] = []
        let now = Date()

        for location in Self.identifierLocations {
            let dir = Environment.inHome(location.path)
            guard let entries = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: []) else { continue }

            for entry in entries {
                var name = entry.lastPathComponent
                if let suffix = location.suffix {
                    guard name.hasSuffix(suffix) else { continue }
                    name = String(name.dropLast(suffix.count))
                }
                guard BundleIdentifier.looksLikeIdentifier(name),
                      !name.hasPrefix("com.apple."),
                      !isClaimedByInstalledApp(name, installed: installed)
                else { continue }

                // Still-registered launchd labels mean a background component
                // is alive even though no .app exists — an updater, a VPN
                // helper. Those are not orphans.
                if live.contains(where: { name == $0 || name.hasPrefix($0 + ".") || $0.hasPrefix(name + ".") }) {
                    continue
                }

                let modified = (try? entry.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate
                if let modified, now.timeIntervalSince(modified) < minimumAge { continue }

                if let denial = Denylist.check(entry) { suppressed.append(denial.description); continue }

                let age = modified.map { " · untouched for \(Self.days(since: $0, now: now)) days" } ?? ""
                items.append(ScanItem(
                    url: entry,
                    category: location.category,
                    confidence: confidence(for: name),
                    reason: "no installed app owns \(name)\(age)",
                    requiresRoot: false
                ))
            }
        }
        return ScanResult(scannerID: id, title: title, items: sized(items), suppressed: suppressed)
    }

    /// A three-part reverse-DNS name is a strong signal of an app identifier.
    /// Two-part names ("com.something") are more often daemons and vendor
    /// scaffolding, so they are graded lower and need explicit selection.
    private func confidence(for identifier: String) -> Confidence {
        identifier.split(separator: ".").count >= 3 ? .exact : .likely
    }


    /// An identifier is claimed if any installed app owns it or owns a parent
    /// of it — "com.foo.Bar.Helper" belongs to installed "com.foo.Bar".
    private func isClaimedByInstalledApp(_ name: String, installed: Set<String>) -> Bool {
        if installed.contains(name) { return true }
        return installed.contains {
            BundleIdentifier.isSelfOrChild(name, of: $0) || BundleIdentifier.isSelfOrChild($0, of: name)
        }
    }

    /// launchd labels registered in any agent or daemon directory.
    private func liveLaunchdLabels() -> Set<String> {
        var labels = Set<String>()
        let dirs = [
            Environment.inHome("Library/LaunchAgents"),
            URL(fileURLWithPath: "/Library/LaunchAgents"),
            URL(fileURLWithPath: "/Library/LaunchDaemons"),
        ]
        for dir in dirs {
            for entry in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] {
                guard entry.hasSuffix(".plist") else { continue }
                labels.insert(String(entry.dropLast(6)))
            }
        }
        return labels
    }

    private static func days(since date: Date, now: Date) -> Int {
        Int(now.timeIntervalSince(date) / 86_400)
    }
}
