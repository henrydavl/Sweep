import SwiftUI
import UniformTypeIdentifiers
import SweepCore

struct UninstallPane: View {
    @Bindable var environment: AppEnvironmentModel

    @State private var selectedApp: InstalledApp?
    @State private var session = ScanSession()
    @State private var confirming = false
    @State private var isDropTarget = false

    var body: some View {
        HSplitView {
            appList.frame(minWidth: 220, idealWidth: 280, maxWidth: 360)
            detail.frame(minWidth: 380)
        }
        .navigationTitle("Uninstall")
        .task { if environment.apps.isEmpty { await environment.refresh() } }
        .confirmationDialog(
            "Remove \(selectedApp?.name ?? "app") and \(session.selectedItems.count) related items?",
            isPresented: $confirming
        ) {
            Button("Move to Trash", role: .destructive) {
                Task {
                    await session.remove(mode: .trash)
                    await environment.refresh()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(DiskSize.format(session.selectedBytes)) goes to the Trash. Quit the app first if it is running.")
        }
    }

    private var appList: some View {
        VStack(spacing: 0) {
            searchField
            Divider()
            list
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search apps", text: $environment.searchText)
                .textFieldStyle(.plain)
            if !environment.searchText.isEmpty {
                Button {
                    environment.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
    }

    private var list: some View {
        List(environment.filteredApps, selection: Binding(
            get: { selectedApp?.id },
            set: { id in
                selectedApp = environment.apps.first { $0.id == id }
                if let app = selectedApp {
                    Task { await session.scan(using: UninstallScanner(app: app)) }
                }
            })
        ) { app in
            HStack(spacing: 8) {
                Image(nsImage: environment.icon(for: app))
                    .resizable().frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text(app.name).lineLimit(1)
                    Text(app.bundleID).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .tag(app.id)
        }
    }

    @ViewBuilder
    private var detail: some View {
        VStack(spacing: 0) {
            if let app = selectedApp {
                appHeader(app)
                Divider()
                if session.isScanning && session.result == nil {
                    ProgressView("Looking for leftovers…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    resultsList
                    ActionBar(session: session, allowHardDelete: false,
                              hardDelete: .constant(false)) { confirming = true }
                }
            } else {
                dropZone
            }
        }
    }

    private func appHeader(_ app: InstalledApp) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: environment.icon(for: app)).resizable().frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name).font(.title2.weight(.semibold))
                Text([app.version.map { "Version \($0)" }, app.bundleID]
                        .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let result = session.result {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(DiskSize.format(result.totalSize))
                        .font(.title3.monospacedDigit().weight(.medium))
                    Text("\(result.items.count) items").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
    }

    private var resultsList: some View {
        List {
            ForEach(session.grouped, id: \.category) { group in
                Section {
                    ForEach(group.items) { item in
                        ItemRow(item: item, isSelected: session.isSelected(item)) { session.toggle(item) }
                    }
                } header: {
                    HStack {
                        Label(group.category.title, systemImage: group.category.symbol)
                        Spacer()
                        Button("All") { session.setSelection(true, for: group.items) }
                        Button("None") { session.setSelection(false, for: group.items) }
                    }
                    .font(.caption)
                }
            }
            if let report = session.report { ReportFooter(report: report) }
        }
        .listStyle(.inset)
    }

    /// Dragging the app in is how most people expect an uninstaller to work,
    /// and it handles apps outside the standard search folders.
    private var dropZone: some View {
        ContentUnavailableView {
            Label("Pick an app", systemImage: "arrow.down.app")
        } description: {
            Text("Choose one on the left, or drag an app here from Finder.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(isDropTarget ? Color.accentColor.opacity(0.1) : .clear)
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: { $0.pathExtension == "app" }),
                  let app = AppInventory.read(url) else { return false }
            selectedApp = app
            Task { await session.scan(using: UninstallScanner(app: app)) }
            return true
        } isTargeted: { isDropTarget = $0 }
    }
}
