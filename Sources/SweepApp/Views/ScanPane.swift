import SwiftUI
import SweepCore

/// Results view shared by the junk, developer, and orphan scanners.
struct ScanPane: View {
    let title: String
    let subtitle: String
    let makeScanner: () -> any Scanning
    let allowHardDelete: Bool

    @State private var session = ScanSession()
    @State private var hardDelete = false
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if session.isScanning && session.result == nil {
                ProgressView("Scanning…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if session.result == nil {
                emptyState
            } else if session.items.isEmpty {
                ContentUnavailableView("Nothing to clean",
                                       systemImage: "checkmark.circle",
                                       description: Text("This scan found no removable items."))
            } else {
                resultsList
                ActionBar(session: session, allowHardDelete: allowHardDelete,
                          hardDelete: $hardDelete) { confirming = true }
            }
        }
        .navigationTitle(title)
        .task { if session.result == nil { await session.scan(using: makeScanner()) } }
        .confirmationDialog(confirmTitle, isPresented: $confirming) {
            Button(hardDelete ? "Delete Permanently" : "Move to Trash",
                   role: .destructive) {
                Task { await session.remove(mode: hardDelete ? .permanent : .trash) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(hardDelete
                 ? "These files will be deleted immediately and cannot be recovered."
                 : "Everything goes to the Trash, so you can put it back if something breaks.")
        }
    }

    private var confirmTitle: String {
        "\(session.selectedItems.count) items · \(DiskSize.format(session.selectedBytes))"
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title2.weight(.semibold))
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let result = session.result {
                Text(DiskSize.format(result.totalSize))
                    .font(.title3.monospacedDigit().weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Button {
                Task { await session.scan(using: makeScanner()) }
            } label: {
                Label("Rescan", systemImage: "arrow.clockwise")
            }
            .disabled(session.isScanning)
        }
        .padding(12)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Ready to scan", systemImage: "magnifyingglass")
        } description: {
            Text(subtitle)
        } actions: {
            Button("Scan") { Task { await session.scan(using: makeScanner()) } }
        }
    }

    private var resultsList: some View {
        List {
            ForEach(session.grouped, id: \.category) { group in
                Section {
                    ForEach(group.items) { item in
                        ItemRow(item: item, isSelected: session.isSelected(item)) {
                            session.toggle(item)
                        }
                    }
                } header: {
                    HStack {
                        Label(group.category.title, systemImage: group.category.symbol)
                        Text(DiskSize.format(group.items.reduce(0) { $0 + max(0, $1.size) }))
                            .foregroundStyle(.secondary)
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
}

struct ReportFooter: View {
    let report: RemovalReport
    var body: some View {
        Section {
            Label("Freed \(DiskSize.format(report.freedBytes))", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
            ForEach(report.failures, id: \.path) { failure in
                Label("\(failure.path) — \(failure.error ?? "")", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange)
            }
            ForEach(report.refused, id: \.self) { refusal in
                Label(refusal, systemImage: "hand.raised")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
