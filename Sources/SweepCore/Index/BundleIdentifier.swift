import Foundation

public enum BundleIdentifier {

    /// Reverse-DNS prefixes that actually begin a bundle identifier. Without
    /// this, any dotted filename qualifies — "main.kts.compiled.cache" is a
    /// Kotlin scripting artifact, not an app.
    private static let knownPrefixes: Set<String> = [
        "com", "org", "net", "io", "co", "de", "uk", "ru", "fr", "jp", "cn",
        "nl", "it", "es", "se", "pl", "br", "au", "ca", "in", "eu", "ch", "at",
        "me", "tv", "ai", "sh", "gg", "us", "ly", "app", "dev", "xyz", "info",
        "cloud", "group", "systemgroup", "digital",
    ]

    private static let allowedCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")

    /// Whether a filename is shaped like a bundle identifier.
    ///
    /// This is load-bearing for correctness, not just tidiness: when a name is
    /// identifier-shaped and did not match the target's identifier, it belongs
    /// to a *different* app, and must never fall through to name-similarity
    /// matching — otherwise "com.example.WidgetOther" looks like a leftover of
    /// "Widget".
    public static func looksLikeIdentifier(_ name: String) -> Bool {
        let parts = name.split(separator: ".")
        guard parts.count >= 2, !name.hasPrefix("."), !name.hasSuffix(".") else { return false }
        guard knownPrefixes.contains(parts[0].lowercased()) else { return false }
        return name.unicodeScalars.allSatisfy(allowedCharacters.contains)
    }

    /// True when `identifier` is the app's own identifier or one of its
    /// sub-components (a helper, XPC service, or extension).
    public static func isSelfOrChild(_ identifier: String, of parent: String) -> Bool {
        identifier == parent || identifier.hasPrefix(parent + ".")
    }
}
