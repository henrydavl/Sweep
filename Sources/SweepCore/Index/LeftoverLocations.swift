import Foundation

/// How entries inside a leftover directory are named, which determines how we
/// decide whether one belongs to a given app.
public enum NamingScheme: Sendable {
    /// Child directory named exactly the bundle identifier.
    /// e.g. ~/Library/Caches/com.foo.Bar
    case bundleID
    /// `<bundleID><suffix>` — plists, saved state, cookie jars.
    case bundleIDWithSuffix(String)
    /// `<bundleID>.<UUID>.plist`, the ByHost preferences convention.
    case bundleIDByHost
    /// `<TEAMID>.<anything>` — group containers. Matched on the team prefix or
    /// on a contained bundle identifier.
    case teamPrefixed
    /// Arbitrary human names. Only ever a fuzzy match on the app's display name.
    case freeform
    /// A launchd plist whose filename contains an identifier.
    case launchdPlist
}

public struct LeftoverLocation: Sendable {
    public let url: URL
    public let category: ItemKind
    public let scheme: NamingScheme
    public let requiresRoot: Bool
    /// Shown in the UI so a user can see which directory a match came from.
    public let label: String

    public var exists: Bool { FileManager.default.fileExists(atPath: url.path) }
}

public enum LeftoverLocations {

    /// Everything under the user's home. Removable without elevation.
    public static var userDomain: [LeftoverLocation] {
        func loc(_ path: String, _ category: ItemKind, _ scheme: NamingScheme) -> LeftoverLocation {
            LeftoverLocation(url: Environment.inHome(path), category: category,
                             scheme: scheme, requiresRoot: false, label: "~/\(path)")
        }
        return [
            loc("Library/Application Support",        .supportData,  .freeform),
            loc("Library/Containers",                 .supportData,  .bundleID),
            loc("Library/Group Containers",           .supportData,  .teamPrefixed),
            loc("Library/Caches",                     .cache,        .bundleID),
            loc("Library/Preferences",                .preferences,  .bundleIDWithSuffix(".plist")),
            loc("Library/Preferences/ByHost",         .preferences,  .bundleIDByHost),
            loc("Library/Saved Application State",    .savedState,   .bundleIDWithSuffix(".savedState")),
            loc("Library/HTTPStorages",               .webData,      .bundleID),
            loc("Library/WebKit",                     .webData,      .bundleID),
            loc("Library/Cookies",                    .webData,      .bundleIDWithSuffix(".binarycookies")),
            loc("Library/Application Scripts",        .supportData,  .bundleID),
            loc("Library/LaunchAgents",               .launchItem,   .launchdPlist),
            loc("Library/Logs",                       .log,          .freeform),
            loc("Library/Caches/com.apple.helpd",     .cache,        .freeform),
        ].filter(\.exists)
    }

    /// Outside the home directory. Detected and reported, but removal needs
    /// root — v1 surfaces these with a copyable command rather than eleveating.
    public static var systemDomain: [LeftoverLocation] {
        func loc(_ path: String, _ category: ItemKind, _ scheme: NamingScheme) -> LeftoverLocation {
            LeftoverLocation(url: URL(fileURLWithPath: path), category: category,
                             scheme: scheme, requiresRoot: true, label: path)
        }
        return [
            loc("/Library/Application Support",   .supportData, .freeform),
            loc("/Library/Caches",                .cache,       .bundleID),
            loc("/Library/Preferences",           .preferences, .bundleIDWithSuffix(".plist")),
            loc("/Library/LaunchAgents",          .launchItem,  .launchdPlist),
            loc("/Library/LaunchDaemons",         .launchItem,  .launchdPlist),
            loc("/Library/PrivilegedHelperTools", .launchItem,  .launchdPlist),
            loc("/Library/Logs",                  .log,         .freeform),
        ].filter(\.exists)
    }

    public static var all: [LeftoverLocation] { userDomain + systemDomain }
}
