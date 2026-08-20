import Foundation

public struct InstalledApp: Sendable, Identifiable, Hashable, Codable {
    public var id: String { url.path }

    public let url: URL
    /// Filename without ".app" — what the user calls it, and what folders on
    /// disk are usually named after.
    public let name: String
    public let bundleID: String
    public let version: String?
    /// Labels from `SMPrivilegedExecutables` — privileged helpers the app
    /// installs into /Library/PrivilegedHelperTools and /Library/LaunchDaemons.
    /// These are the leftovers people most often miss.
    public let helperLabels: [String]
    /// App group identifiers declared in the bundle, if any.
    public let groupIDs: [String]

    public var isSystemApp: Bool {
        url.path.hasPrefix("/System/") || bundleID.hasPrefix("com.apple.")
    }

    /// Team identifier from the code signature. Not read eagerly — it costs a
    /// `codesign` spawn per app, which is wasteful across a whole inventory but
    /// cheap for the single app being uninstalled. It is what lets us match
    /// team-prefixed group containers like "4R6749AYRE.com.pixelmator".
    public func teamIdentifier() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        p.arguments = ["-dv", "--verbose=4", url.path]
        let pipe = Pipe()
        p.standardError = pipe          // codesign writes its report to stderr
        p.standardOutput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()

        return String(decoding: data, as: UTF8.self)
            .split(separator: "\n")
            .first { $0.hasPrefix("TeamIdentifier=") }
            .map { String($0.dropFirst("TeamIdentifier=".count)) }
            .flatMap { $0 == "not set" ? nil : $0 }
    }
}

public enum AppInventory {

    /// Directories searched for applications. `/System/Applications` is
    /// deliberately absent — those are not removable and listing them only
    /// invites accidents.
    public static var searchRoots: [URL] {
        [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/Applications/Utilities"),
            Environment.inHome("Applications"),
        ].filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// All installed applications, including ones nested one level inside a
    /// vendor folder (Adobe and Microsoft both ship this way).
    public static func all() -> [InstalledApp] {
        var seen = Set<String>()
        var apps: [InstalledApp] = []

        for root in searchRoots {
            for entry in (try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles])) ?? [] {

                if entry.pathExtension == "app" {
                    if let app = read(entry), seen.insert(app.url.path).inserted { apps.append(app) }
                } else if entry.hasDirectoryPath {
                    // One level down only — deep recursion into /Applications
                    // walks entire app bundles for no benefit.
                    for nested in (try? FileManager.default.contentsOfDirectory(
                        at: entry, includingPropertiesForKeys: nil,
                        options: [.skipsHiddenFiles])) ?? [] where nested.pathExtension == "app" {
                        if let app = read(nested), seen.insert(app.url.path).inserted { apps.append(app) }
                    }
                }
            }
        }
        return apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Reads an app's Info.plist directly rather than through `Bundle`, which
    /// would load and cache executable metadata we do not need.
    public static func read(_ appURL: URL) -> InstalledApp? {
        let plistURL = appURL.appending(path: "Contents/Info.plist")
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data, format: nil) as? [String: Any],
              let bundleID = plist["CFBundleIdentifier"] as? String
        else { return nil }

        let helpers = (plist["SMPrivilegedExecutables"] as? [String: Any])?.keys.sorted() ?? []
        let groups = plist["com.apple.security.application-groups"] as? [String] ?? []

        return InstalledApp(
            url: appURL.standardizedFileURL,
            name: appURL.deletingPathExtension().lastPathComponent,
            bundleID: bundleID,
            version: plist["CFBundleShortVersionString"] as? String,
            helperLabels: helpers,
            groupIDs: groups
        )
    }

    /// Resolves a user-supplied argument — a path, or an app name — to an app.
    public static func resolve(_ argument: String) -> InstalledApp? {
        let expanded = (argument as NSString).expandingTildeInPath
        if FileManager.default.fileExists(atPath: expanded), expanded.hasSuffix(".app") {
            return read(URL(fileURLWithPath: expanded))
        }
        let needle = argument.hasSuffix(".app") ? String(argument.dropLast(4)) : argument
        let apps = all()
        return apps.first { $0.name.caseInsensitiveCompare(needle) == .orderedSame }
            ?? apps.first { $0.bundleID.caseInsensitiveCompare(needle) == .orderedSame }
            ?? apps.first { $0.name.localizedCaseInsensitiveContains(needle) }
    }

    /// Bundle identifiers of every currently installed app. The orphan scanner
    /// treats any identifier-shaped leftover *not* in this set as abandoned.
    public static func installedBundleIDs() -> Set<String> {
        Set(all().map(\.bundleID))
    }
}
