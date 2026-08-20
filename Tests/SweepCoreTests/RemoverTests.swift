import Testing
import Foundation
@testable import SweepCore

@Suite("Remover", .serialized)
struct RemoverTests {

    /// A scratch directory deep enough inside ~/Library to pass the structural
    /// guard, so we exercise the real code path rather than a special case.
    private func scratch() throws -> URL {
        let url = Environment.inHome("Library/Application Support/Sweep/tests/\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("re-checks the denylist even when a scanner emitted the item")
    func independentlyRefuses() throws {
        // Simulates a scanner bug: an item that should never have been produced.
        let dangerous = ScanItem(url: Environment.inHome("Documents"),
                                 category: .cache, confidence: .exact, reason: "bug")
        let report = try Remover().remove([dangerous], mode: .trash, dryRun: false)

        #expect(report.outcomes.isEmpty)
        #expect(report.refused.count == 1)
        #expect(FileManager.default.fileExists(atPath: Environment.inHome("Documents").path))
    }

    @Test("permanent delete is blocked for categories that hold user data")
    func permanentBlockedForUserData() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "prefs.plist")
        try Data("x".utf8).write(to: file)

        let item = ScanItem(url: file, category: .preferences, confidence: .exact, reason: "test")
        let report = try Remover().remove([item], mode: .permanent, dryRun: false)

        #expect(report.refused.count == 1)
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test("dry run touches nothing")
    func dryRunIsInert() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "cache.bin")
        try Data(repeating: 0, count: 1024).write(to: file)

        let item = ScanItem(url: file, category: .cache, confidence: .exact, reason: "test", size: 1024)
        let report = try Remover().remove([item], mode: .trash, dryRun: true)

        #expect(report.outcomes.first?.succeeded == true)
        #expect(FileManager.default.fileExists(atPath: file.path), "dry run must not delete")
    }

    @Test("trashing moves the file and reports where it went")
    func trashIsRecoverable() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "sweep-trash-test.bin")
        try Data(repeating: 7, count: 2048).write(to: file)

        let item = ScanItem(url: file, category: .cache, confidence: .exact, reason: "test", size: 2048)
        let report = try Remover().remove([item], mode: .trash, dryRun: false)

        let outcome = try #require(report.outcomes.first)
        #expect(outcome.succeeded)
        #expect(!FileManager.default.fileExists(atPath: file.path), "original should be gone")

        let trashed = try #require(outcome.trashedTo)
        #expect(FileManager.default.fileExists(atPath: trashed), "must be recoverable from the Trash")
        try? FileManager.default.removeItem(atPath: trashed)   // clean up the Trash
    }

    @Test("writes a manifest before removing")
    func writesManifest() throws {
        let dir = try scratch()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "manifest-test.bin")
        try Data(repeating: 1, count: 16).write(to: file)

        let before = (try? FileManager.default.contentsOfDirectory(
            atPath: Remover.manifestDirectory.path))?.count ?? 0

        let item = ScanItem(url: file, category: .cache, confidence: .exact, reason: "test", size: 16)
        let report = try Remover().remove([item], mode: .trash, dryRun: false)
        if let trashed = report.outcomes.first?.trashedTo {
            try? FileManager.default.removeItem(atPath: trashed)
        }

        let after = try FileManager.default.contentsOfDirectory(atPath: Remover.manifestDirectory.path)
        #expect(after.count == before + 1)
    }
}
