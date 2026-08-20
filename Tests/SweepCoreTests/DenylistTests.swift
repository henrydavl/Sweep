import Testing
import Foundation
@testable import SweepCore

private func home(_ path: String) -> URL { Environment.inHome(path) }

@Suite("Denylist")
struct DenylistTests {

    @Test("refuses the container directories themselves", arguments: [
        "Library", "Library/Caches", "Library/Application Support",
        "Library/Containers", "Library/Preferences", "Library/Developer/Xcode",
        ".Trash",
    ])
    func refusesContainers(path: String) {
        #expect(Denylist.check(home(path)) != nil, "\(path) must never be removable")
    }

    @Test("refuses irreplaceable data", arguments: [
        "Library/Keychains/login.keychain-db",
        "Library/Mobile Documents/com~apple~CloudDocs",
        "Library/CloudStorage/Dropbox",
        "Library/Application Support/MobileSync/Backup",
        "Library/Autosave Information/Untitled.rtf",
        "Documents/taxes.pdf",
        "Desktop/notes.txt",
        "Library/Developer/CoreSimulator/Devices/ABC-123",
        "Library/Developer/Xcode/UserData/KeyBindings",
        ".ssh/id_ed25519",
    ])
    func refusesProtected(path: String) {
        #expect(Denylist.check(home(path)) != nil, "\(path) must be protected")
    }

    @Test("allows ordinary leftovers")
    func allowsLeftovers() {
        #expect(Denylist.check(home("Library/Caches/com.example.App")) == nil)
        #expect(Denylist.check(home("Library/Application Support/SomeApp")) == nil)
        #expect(Denylist.check(home("Library/Preferences/com.example.App.plist")) == nil)
        #expect(Denylist.check(home("Library/Developer/Xcode/DerivedData/App-abc")) == nil)
    }

    @Test("protects Apple settings but not Apple caches")
    func appleDomain() {
        // Preferences and support data for Apple software are off limits…
        #expect(Denylist.check(home("Library/Preferences/com.apple.finder.plist")) != nil)
        #expect(Denylist.check(home("Library/Containers/com.apple.Notes")) != nil)
        // …while their caches are rebuildable and fair game.
        #expect(Denylist.check(home("Library/Caches/com.apple.Safari")) == nil)
    }

    @Test("refuses system roots")
    func systemRoots() {
        for path in ["/", "/System/Library", "/usr/bin/swift", "/Applications", "/Library"] {
            #expect(Denylist.check(URL(fileURLWithPath: path)) != nil, "\(path) must be refused")
        }
    }

    @Test("a symlink cannot be used to reach protected data")
    func symlinkEscape() throws {
        let fm = FileManager.default
        let cache = home("Library/Caches/sweep-symlink-test")
        try? fm.removeItem(at: cache)
        defer { try? fm.removeItem(at: cache) }

        // A cache entry that actually points at Documents must still be refused.
        try fm.createSymbolicLink(at: cache, withDestinationURL: home("Documents"))
        #expect(Denylist.check(cache) != nil, "symlink to a protected path must be refused")
    }
}
