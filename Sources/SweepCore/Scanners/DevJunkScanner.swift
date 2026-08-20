import Foundation

/// Xcode and toolchain build residue. On a working machine this is almost
/// always the single biggest recoverable category.
public struct DevJunkScanner: Scanning {
    public let id = "dev"
    public let title = "Developer junk"
    public let summary = "Build products, device support, and package caches Xcode will rebuild."

    public init() {}

    /// `children: true` lists each entry individually so the user can keep some
    /// and drop others; otherwise the directory is offered whole.
    struct Source {
        let path: String
        let category: ItemKind
        let confidence: Confidence
        let reason: String
        let children: Bool
    }

    private static let sources: [Source] = [
        .init(path: "Library/Developer/Xcode/DerivedData", category: .developerJunk,
              confidence: .exact, reason: "build products, regenerated on next build", children: true),
        .init(path: "Library/Developer/Xcode/iOS DeviceSupport", category: .developerJunk,
              confidence: .exact, reason: "symbols for a connected device, re-downloaded on reconnect", children: true),
        .init(path: "Library/Developer/Xcode/watchOS DeviceSupport", category: .developerJunk,
              confidence: .exact, reason: "watchOS device symbols", children: true),
        .init(path: "Library/Developer/Xcode/tvOS DeviceSupport", category: .developerJunk,
              confidence: .exact, reason: "tvOS device symbols", children: true),
        .init(path: "Library/Developer/XCTestDevices", category: .developerJunk,
              confidence: .exact, reason: "throwaway test simulators", children: true),
        .init(path: "Library/Developer/CoreSimulator/Caches", category: .developerJunk,
              confidence: .exact, reason: "simulator runtime cache", children: false),
        .init(path: "Library/Caches/com.apple.dt.Xcode", category: .developerJunk,
              confidence: .exact, reason: "Xcode's own cache", children: false),
        .init(path: "Library/Caches/org.swift.swiftpm", category: .developerJunk,
              confidence: .exact, reason: "Swift Package Manager clone cache", children: false),
        .init(path: "Library/Caches/CocoaPods", category: .developerJunk,
              confidence: .exact, reason: "CocoaPods spec and pod cache", children: false),
        .init(path: "Library/Caches/Homebrew", category: .developerJunk,
              confidence: .exact, reason: "downloaded bottles, re-fetched on demand", children: false),
        .init(path: "Library/Caches/node-gyp", category: .developerJunk,
              confidence: .exact, reason: "node-gyp headers", children: false),
        // Archives hold the dSYMs needed to symbolicate crash reports from
        // shipped builds. Never pre-selected.
        .init(path: "Library/Developer/Xcode/Archives", category: .developerJunk,
              confidence: .fuzzy, reason: "archived build — holds dSYMs for symbolicating released versions", children: true),
    ]

    public func scan() async -> ScanResult {
        var items: [ScanItem] = []
        var suppressed: [String] = []
        let fm = FileManager.default

        for source in Self.sources {
            let root = Environment.inHome(source.path)
            guard fm.fileExists(atPath: root.path) else { continue }

            let targets: [URL]
            if source.children {
                targets = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil,
                                                        options: [.skipsHiddenFiles])) ?? [])
            } else {
                targets = [root]
            }

            for target in targets {
                if let denial = Denylist.check(target) { suppressed.append(denial.description); continue }
                let size = DiskSize.of(target)
                guard size > 0 else { continue }
                items.append(ScanItem(url: target, category: source.category,
                                      confidence: source.confidence, reason: source.reason,
                                      size: size, requiresRoot: false))
            }
        }

        items.sort { $0.size > $1.size }
        return ScanResult(scannerID: id, title: title, items: items, suppressed: suppressed)
    }

    /// Cache directories this scanner already reports. `JunkScanner` skips them
    /// so a combined scan does not list the same path twice and then fail the
    /// second removal.
    public static var ownedCacheNames: Set<String> {
        Set(sources.compactMap { source in
            source.path.hasPrefix("Library/Caches/")
                ? String(source.path.dropFirst("Library/Caches/".count)) : nil
        })
    }

    /// Unavailable simulators are removed through `simctl`, not by deleting
    /// directories — the device set has an index that must stay consistent.
    public static func unavailableSimulatorCommand() -> String {
        "xcrun simctl delete unavailable"
    }
}
