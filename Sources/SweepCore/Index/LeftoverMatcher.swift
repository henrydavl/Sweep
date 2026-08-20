import Foundation

/// The identity of the thing we are hunting leftovers for. Kept separate from
/// `InstalledApp` so the orphan scanner — which works from a bundle identifier
/// with no app behind it — can use the same matching rules.
public struct MatchTarget: Sendable {
    public let bundleID: String
    /// Display names to try for freeform directories. Usually one; vendor apps
    /// sometimes need a second ("Visual Studio Code" and "Code").
    public let names: [String]
    public let teamID: String?
    public let helperLabels: [String]

    public init(bundleID: String, names: [String], teamID: String? = nil, helperLabels: [String] = []) {
        self.bundleID = bundleID
        self.names = names.filter { !$0.isEmpty }
        self.teamID = teamID
        self.helperLabels = helperLabels
    }

    public init(app: InstalledApp, resolveTeamID: Bool = true) {
        self.init(bundleID: app.bundleID,
                  names: [app.name],
                  teamID: resolveTeamID ? app.teamIdentifier() : nil,
                  helperLabels: app.helperLabels)
    }

    /// Trailing component of the identifier — "com.pixelmator.Pixelmator" → "Pixelmator".
    /// Often the on-disk folder name when the display name differs.
    var identifierLeaf: String? {
        let leaf = bundleID.split(separator: ".").last.map(String.init)
        return (leaf?.count ?? 0) >= 4 ? leaf : nil
    }
}

public enum LeftoverMatcher {

    /// Names too generic to fuzzy-match on. A folder called "Google" or
    /// "Adobe" belongs to a whole vendor, not to the one app being removed.
    private static let vendorNames: Set<String> = [
        "adobe", "google", "microsoft", "apple", "mozilla", "oracle", "java",
        "jetbrains", "unity", "steam", "epic games", "logitech", "dropbox",
        "crashreporter", "caches", "temp", "tmp", "logs", "updater", "common",
    ]

    /// Decides whether `entryName` inside a location with `scheme` belongs to
    /// `target`, and how sure we are.
    public static func match(entryName: String, scheme: NamingScheme, target: MatchTarget)
        -> (confidence: Confidence, reason: String)? {

        let bid = target.bundleID

        switch scheme {
        case .bundleID:
            if entryName == bid { return (.exact, "bundle id \(bid)") }
            // Sub-identifiers: helpers, XPC services, extensions.
            if entryName.hasPrefix(bid + ".") { return (.exact, "sub-identifier of \(bid)") }
            return freeform(entryName, target)

        case .bundleIDWithSuffix(let suffix):
            guard entryName.hasSuffix(suffix) else { return nil }
            let stem = String(entryName.dropLast(suffix.count))
            if stem == bid { return (.exact, "bundle id \(bid)") }
            if stem.hasPrefix(bid + ".") { return (.exact, "sub-identifier of \(bid)") }
            return nil

        case .bundleIDByHost:
            // <bundleID>.<hardware UUID>.plist
            guard entryName.hasSuffix(".plist"), entryName.hasPrefix(bid + ".") else { return nil }
            return (.exact, "ByHost preferences for \(bid)")

        case .teamPrefixed:
            if entryName.contains(bid) { return (.exact, "group container for \(bid)") }
            if let team = target.teamID, entryName.hasPrefix(team + ".") {
                // Same developer, but possibly a group shared with their other
                // apps — never safe to assume it is only this one's.
                return (.likely, "group container for team \(team)")
            }
            return nil

        case .launchdPlist:
            let stem = entryName.hasSuffix(".plist") ? String(entryName.dropLast(6)) : entryName
            if stem == bid || stem.hasPrefix(bid + ".") {
                return (.exact, "launch item for \(bid)")
            }
            if target.helperLabels.contains(stem) {
                return (.exact, "privileged helper declared by the app")
            }
            return freeform(stem, target)

        case .freeform:
            if entryName == bid { return (.exact, "bundle id \(bid)") }
            if entryName.hasPrefix(bid + ".") { return (.exact, "sub-identifier of \(bid)") }
            return freeform(entryName, target)
        }
    }

    /// Name-similarity matching, used where directories are named by humans.
    /// Deliberately conservative: an exact name is `.likely` at best, never
    /// `.exact`, because two vendors can ship apps with the same name.
    private static func freeform(_ entryName: String, _ target: MatchTarget) -> (Confidence, String)? {
        // An identifier-shaped name that reached here failed the identifier
        // tests above, which means it belongs to a different app. Name
        // similarity would wrongly claim it — "com.example.WidgetOther"
        // contains "widget".
        guard !BundleIdentifier.looksLikeIdentifier(entryName) else { return nil }

        let entry = entryName.lowercased()
        guard !vendorNames.contains(entry) else { return nil }

        var candidates = target.names
        if let leaf = target.identifierLeaf { candidates.append(leaf) }

        for name in candidates {
            let n = name.lowercased()
            guard n.count >= 4, !vendorNames.contains(n) else { continue }

            if entry == n { return (.likely, "folder named after \(name)") }
            if normalize(entry) == normalize(n) { return (.likely, "folder name matches \(name)") }
            // Containment is the weakest signal and produces most false
            // positives, so it is capped at .fuzzy and never pre-selected.
            if entry.contains(n) || n.contains(entry) {
                return (.fuzzy, "folder name resembles \(name)")
            }
        }
        return nil
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Scans one location for everything belonging to `target`.
    /// Denylisted paths are reported separately rather than silently dropped.
    public static func scan(location: LeftoverLocation, target: MatchTarget)
        -> (items: [ScanItem], suppressed: [String]) {

        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: location.url, includingPropertiesForKeys: nil, options: []) else {
            return ([], [])
        }

        var items: [ScanItem] = []
        var suppressed: [String] = []

        for entry in entries {
            let name = entry.lastPathComponent
            guard name != ".DS_Store",
                  let (confidence, reason) = match(entryName: name, scheme: location.scheme, target: target)
            else { continue }

            if let denial = Denylist.check(entry) {
                suppressed.append(denial.description)
                continue
            }
            items.append(ScanItem(
                url: entry,
                category: location.category,
                confidence: confidence,
                reason: "\(reason) · \(location.label)"
            ))
        }
        return (items, suppressed)
    }
}
