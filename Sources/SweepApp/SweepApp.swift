import SwiftUI
import SweepCore

@main
struct SweepApp: App {
    @State private var environment = AppEnvironmentModel()

    var body: some Scene {
        WindowGroup {
            ContentView(environment: environment)
                .frame(minWidth: 1000, idealWidth: 1120,
                       minHeight: 600, idealHeight: 720)
        }
        // Without this the window can be restored narrower than the split view's
        // own minimums, which silently clips the sidebar labels instead of
        // refusing to shrink.
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1060, height: 680)
        .windowToolbarStyle(.unified)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

enum Pane: String, Hashable, CaseIterable, Identifiable {
    case uninstall, orphans, junk, developer
    var id: String { rawValue }

    var title: String {
        switch self {
        case .uninstall: "Uninstall"
        case .orphans: "Leftovers"
        case .junk: "System Junk"
        case .developer: "Developer"
        }
    }
    var symbol: String {
        switch self {
        case .uninstall: "trash.square"
        case .orphans: "questionmark.folder"
        case .junk: "sparkles"
        case .developer: "hammer"
        }
    }
}

struct ContentView: View {
    @Bindable var environment: AppEnvironmentModel
    @State private var pane: Pane = .uninstall

    var body: some View {
        NavigationSplitView {
            // The footer is a sibling of the List inside a VStack rather than a
            // safe-area inset, and the column carries an explicit frame as well
            // as the split-view preference. Relying on the preference alone let
            // the sidebar collapse to a stub with its labels clipped.
            VStack(spacing: 0) {
                List(Pane.allCases, selection: $pane) { item in
                    Label(item.title, systemImage: item.symbol).tag(item)
                }
                AccessFooter(environment: environment)
            }
            // No explicit .frame here: it competes with the column preference
            // and the sidebar ends up narrower than its own content, clipping
            // the labels. The preference alone must govern the width.
            .navigationSplitViewColumnWidth(min: 200, ideal: 215, max: 260)
        } detail: {
            VStack(spacing: 0) {
                if !environment.hasFullDiskAccess {
                    AccessBanner(
                        openSettings: environment.openFullDiskAccessSettings,
                        recheck: { Task { await environment.refresh() } }
                    )
                }
                switch pane {
                case .uninstall:
                    UninstallPane(environment: environment)
                case .orphans:
                    ScanPane(title: "Leftovers",
                             subtitle: "Data belonging to apps that are no longer installed.",
                             makeScanner: { OrphanScanner() },
                             allowHardDelete: false)
                case .junk:
                    ScanPane(title: "System Junk",
                             subtitle: "Rebuildable caches, old logs, the Trash, and broken launch items.",
                             makeScanner: { JunkScanner() },
                             allowHardDelete: true)
                case .developer:
                    ScanPane(title: "Developer Junk",
                             subtitle: "Xcode build products and toolchain caches.",
                             makeScanner: { DevJunkScanner() },
                             allowHardDelete: true)
                }
            }
            // A fresh identity per pane keeps each scanner's session and
            // selection independent instead of bleeding across tabs.
            .id(pane)
        }
        .task { await environment.refresh() }
    }
}


/// Always-visible access status. Scans silently return less when Full Disk
/// Access is off, so the state needs to be legible at all times rather than
/// only when something looks wrong.
struct AccessFooter: View {
    @Bindable var environment: AppEnvironmentModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Divider()
            HStack(spacing: 6) {
                Circle()
                    .fill(environment.hasFullDiskAccess ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(environment.hasFullDiskAccess ? "Full access" : "Limited access")
                    .font(.caption)
                Spacer()
                Button {
                    Task { await environment.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise").font(.caption2)
                }
                .buttonStyle(.plain)
                .help("Re-check Full Disk Access")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }
}
