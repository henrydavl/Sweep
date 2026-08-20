import AppKit
import SwiftUI
import SweepCore

/// Shared, app-wide state: what is installed, and whether we are allowed to
/// look at it.
@MainActor
@Observable
final class AppEnvironmentModel {
    var apps: [InstalledApp] = []
    var hasFullDiskAccess: Bool = Environment.hasFullDiskAccess
    var searchText: String = ""

    var filteredApps: [InstalledApp] {
        guard !searchText.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedCaseInsensitiveContains(searchText)
                || $0.bundleID.localizedCaseInsensitiveContains(searchText)
        }
    }

    func refresh() async {
        // Lets the restricted-access UI be exercised without revoking a real
        // grant in System Settings.
        let simulateLimited = ProcessInfo.processInfo.environment["SWEEP_SIMULATE_LIMITED_ACCESS"] != nil
        hasFullDiskAccess = !simulateLimited && Environment.hasFullDiskAccess
        apps = await Task.detached { AppInventory.all().filter { !$0.isSystemApp } }.value
    }

    func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(Environment.fullDiskAccessSettingsURL)
    }

    /// Icons come from the Finder's cache rather than the bundle's resources,
    /// so this works for every app regardless of how it packages its icon.
    nonisolated func icon(for app: InstalledApp) -> NSImage {
        NSWorkspace.shared.icon(forFile: app.url.path)
    }
}

