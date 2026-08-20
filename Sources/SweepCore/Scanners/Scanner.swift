import Foundation

public protocol Scanning: Sendable {
    var id: String { get }
    var title: String { get }
    /// One line explaining what this scanner removes, shown above its results.
    var summary: String { get }
    func scan() async -> ScanResult
}

public extension Scanning {
    /// Fills in sizes after matching. Kept separate from matching because
    /// walking directory trees is by far the slow part, and the UI can show
    /// matches immediately and let sizes arrive after.
    func sized(_ items: [ScanItem]) -> [ScanItem] {
        items.map { var i = $0; i.size = DiskSize.of($0.url); return i }
    }
}
