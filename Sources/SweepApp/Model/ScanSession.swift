import Foundation
import SweepCore

/// One scanner's results plus the user's selection over them.
///
/// Selection is stored as a set of paths rather than of `ScanItem`s so that a
/// re-scan can preserve what the user had ticked.
@MainActor
@Observable
final class ScanSession {
    private(set) var result: ScanResult?
    private(set) var isScanning = false
    private(set) var report: RemovalReport?
    var selection: Set<String> = []
    var showFuzzyMatches = false

    var items: [ScanItem] {
        let all = result?.items ?? []
        return showFuzzyMatches ? all : all.filter { $0.confidence != .fuzzy }
    }

    var grouped: [(category: ItemKind, items: [ScanItem])] {
        Dictionary(grouping: items, by: \.category)
            .map { (category: $0.key, items: $0.value.sorted { $0.size > $1.size }) }
            .sorted { $0.items.reduce(0) { $0 + max(0, $1.size) } > $1.items.reduce(0) { $0 + max(0, $1.size) } }
    }

    var selectedItems: [ScanItem] { items.filter { selection.contains($0.id) && !$0.requiresRoot } }
    var selectedBytes: Int64 { selectedItems.reduce(0) { $0 + max(0, $1.size) } }
    var rootItems: [ScanItem] { items.filter(\.requiresRoot) }

    func scan(using scanner: any Scanning) async {
        isScanning = true
        report = nil
        defer { isScanning = false }

        let fresh = await scanner.scan()
        result = fresh
        // Pre-select only what we are certain about. Likely and fuzzy matches
        // require a deliberate click — that asymmetry is the whole safety model.
        selection = Set(fresh.items.filter { $0.confidence == .exact && !$0.requiresRoot }.map(\.id))
    }

    func toggle(_ item: ScanItem) {
        guard !item.requiresRoot else { return }
        if selection.contains(item.id) { selection.remove(item.id) } else { selection.insert(item.id) }
    }

    func setSelection(_ selected: Bool, for group: [ScanItem]) {
        for item in group where !item.requiresRoot {
            if selected { selection.insert(item.id) } else { selection.remove(item.id) }
        }
    }

    func isSelected(_ item: ScanItem) -> Bool { selection.contains(item.id) }

    func remove(mode: RemovalMode) async {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        isScanning = true
        defer { isScanning = false }

        let outcome = await Task.detached { try? Remover().remove(targets, mode: mode) }.value
        report = outcome

        // Drop what actually went, keep what failed so the user can see it.
        if let outcome {
            let removed = Set(outcome.outcomes.filter(\.succeeded).map(\.path))
            result?.items.removeAll { removed.contains($0.url.path) }
            selection.subtract(removed)
        }
    }
}
