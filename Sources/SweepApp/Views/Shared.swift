import AppKit
import SwiftUI
import SweepCore

extension Confidence {
    var tint: Color {
        switch self {
        case .exact: .green
        case .likely: .orange
        case .fuzzy: .red
        }
    }
    var explanation: String {
        switch self {
        case .exact: "Matched by identifier — this definitely belongs to the app."
        case .likely: "Strong evidence, but shared with the same developer's other apps."
        case .fuzzy: "Name similarity only. Check before removing."
        }
    }
}

struct ConfidenceBadge: View {
    let confidence: Confidence
    var body: some View {
        Text(confidence.label)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(confidence.tint.opacity(0.15), in: Capsule())
            .foregroundStyle(confidence.tint)
            .help(confidence.explanation)
    }
}

extension ItemKind {
    var symbol: String {
        switch self {
        case .application: "app.badge"
        case .supportData: "folder"
        case .cache: "arrow.triangle.2.circlepath"
        case .preferences: "slider.horizontal.3"
        case .log: "doc.text"
        case .launchItem: "bolt"
        case .savedState: "clock.arrow.circlepath"
        case .webData: "globe"
        case .receipt: "receipt"
        case .developerJunk: "hammer"
        case .trash: "trash"
        }
    }
}

func abbreviatePath(_ url: URL) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
}

/// Row for one file or folder. The reason string is always visible — the user
/// should never have to guess why something was matched.
struct ItemRow: View {
    let item: ScanItem
    let isSelected: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Toggle("", isOn: Binding(get: { isSelected }, set: { _ in toggle() }))
                .labelsHidden()
                .disabled(item.requiresRoot)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.displayName).font(.system(.body, design: .default)).lineLimit(1)
                    ConfidenceBadge(confidence: item.confidence)
                    if item.requiresRoot {
                        Text("needs admin").font(.caption2)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Text(abbreviatePath(item.url))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Text(item.reason).font(.caption2).foregroundStyle(.tertiary).lineLimit(2)
            }

            Spacer(minLength: 8)
            Text(DiskSize.format(item.size))
                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .contextMenu {
            Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
        }
    }
}

/// Bottom bar: what is selected, and the one button that acts on it.
struct ActionBar: View {
    let session: ScanSession
    let allowHardDelete: Bool
    @Binding var hardDelete: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("\(session.selectedItems.count) selected · \(DiskSize.format(session.selectedBytes))")
                    .font(.callout.weight(.medium))
                if !session.rootItems.isEmpty {
                    Text("\(session.rootItems.count) items need admin rights and are not included")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("Show uncertain matches", isOn: Binding(
                get: { session.showFuzzyMatches },
                set: { session.showFuzzyMatches = $0 }))
                .toggleStyle(.checkbox).font(.caption)

            if allowHardDelete {
                Toggle("Delete permanently", isOn: $hardDelete)
                    .toggleStyle(.checkbox).font(.caption)
                    .help("Skips the Trash. Blocked for anything that could hold your data.")
            }

            Button(hardDelete ? "Delete Permanently" : "Move to Trash", action: action)
                .keyboardShortcut(.defaultAction)
                .disabled(session.selectedItems.isEmpty || session.isScanning)
                .tint(hardDelete ? .red : .accentColor)
        }
        .padding(12)
        .background(.bar)
    }
}

/// Shown when Full Disk Access is missing, which silently truncates every scan.
struct AccessBanner: View {
    let openSettings: () -> Void
    let recheck: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield").font(.title2).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("Full Disk Access is off").font(.callout.weight(.semibold))
                Text("Without it, scans miss app containers and other protected leftovers.")
                    .font(.caption).foregroundStyle(.secondary)
                    // The banner must yield width rather than demand it. Left to
                    // size itself, its text forced the whole split view wider
                    // than the window, clipping the sidebar and these buttons.
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // fixedSize keeps the buttons at their intrinsic width. Without it
            // the text column absorbs the whole row and the buttons compress
            // to nothing at narrower window sizes.
            Button("Open Settings", action: openSettings).fixedSize()
            Button("Re-check", action: recheck).fixedSize()
        }
        .padding(12)
        .background(.orange.opacity(0.1))
        .overlay(alignment: .bottom) { Divider() }
    }
}
