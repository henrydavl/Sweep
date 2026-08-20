import Foundation
import SweepCore

// Hand-rolled argument parsing keeps the package dependency-free, which means
// it builds offline and the app target pulls in nothing but SweepCore.

let arguments = Array(CommandLine.arguments.dropFirst())
let flags = Set(arguments.filter { $0.hasPrefix("--") })
let positional = arguments.filter { !$0.hasPrefix("--") }
let command = positional.first ?? "help"

let shouldRemove = flags.contains("--remove")
let hardDelete = flags.contains("--hard")
let includeAll = flags.contains("--all")
let asJSON = flags.contains("--json")
let assumeYes = flags.contains("--yes")

// MARK: - Output

enum Style {
    static let enabled = isatty(STDOUT_FILENO) == 1
    static func wrap(_ s: String, _ code: String) -> String { enabled ? "\u{1B}[\(code)m\(s)\u{1B}[0m" : s }
    static func bold(_ s: String) -> String { wrap(s, "1") }
    static func dim(_ s: String) -> String { wrap(s, "2") }
    static func green(_ s: String) -> String { wrap(s, "32") }
    static func yellow(_ s: String) -> String { wrap(s, "33") }
    static func red(_ s: String) -> String { wrap(s, "31") }
    static func cyan(_ s: String) -> String { wrap(s, "36") }
}

func badge(_ confidence: Confidence) -> String {
    switch confidence {
    case .exact:  Style.green("exact ")
    case .likely: Style.yellow("likely")
    case .fuzzy:  Style.red("fuzzy ")
    }
}

func abbreviate(_ url: URL) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
}

/// Items safe to act on without the user picking through the list. Only
/// exact matches qualify unless --all is passed.
func selectable(_ items: [ScanItem]) -> [ScanItem] {
    items.filter { !$0.requiresRoot && (includeAll || $0.confidence == .exact) }
}

func present(_ result: ScanResult) {
    guard !result.items.isEmpty else {
        print("\n\(Style.bold(result.title))\n  \(Style.dim("nothing found"))")
        return
    }
    print("\n\(Style.bold(result.title))  \(Style.dim(result.summaryLine))")

    for item in result.items.sorted(by: { $0.size > $1.size }) {
        let size = DiskSize.format(item.size).padded(to: 10, alignRight: true)
        let root = item.requiresRoot ? Style.red(" [root]") : ""
        print("  \(badge(item.confidence)) \(size)  \(abbreviate(item.url))\(root)")
        print("             \(Style.dim(item.reason))")
    }

    let pickable = selectable(result.items)
    let rootOnly = result.items.filter(\.requiresRoot)
    print("  " + Style.dim(String(repeating: "─", count: 60)))
    print("  \(Style.bold(DiskSize.format(result.totalSize))) across \(result.items.count) items · "
          + "\(Style.bold(DiskSize.format(pickable.reduce(0) { $0 + max(0, $1.size) }))) removable now")
    if !rootOnly.isEmpty {
        print("  \(Style.red("\(rootOnly.count) items need root")) — review them before running any sudo command")
    }
    if !result.suppressed.isEmpty {
        print("  \(Style.dim("\(result.suppressed.count) matches blocked by the safety list"))")
        for line in result.suppressed.prefix(5) { print("    \(Style.dim(line))") }
    }
}

extension ScanResult {
    var summaryLine: String { "\(items.count) items · \(DiskSize.format(totalSize))" }
}

extension String {
    func padded(to width: Int, alignRight: Bool = false) -> String {
        guard count < width else { return self }
        let pad = String(repeating: " ", count: width - count)
        return alignRight ? pad + self : self + pad
    }
}

func emitJSON(_ results: [ScanResult]) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let data = try? encoder.encode(results) { FileHandle.standardOutput.write(data) }
}

// MARK: - Removal

func confirm(_ question: String) -> Bool {
    if assumeYes { return true }
    guard isatty(STDIN_FILENO) == 1 else { return false }
    print("\n\(question) \(Style.dim("[y/N]")) ", terminator: "")
    guard let answer = readLine()?.trimmingCharacters(in: .whitespaces).lowercased() else { return false }
    return answer == "y" || answer == "yes"
}

func performRemoval(_ results: [ScanResult]) {
    // Scanners can legitimately land on the same path — a cache that is both
    // developer junk and an orphaned leftover. Removing it twice fails the
    // second time, so collapse duplicates and anything nested under a selection.
    var items: [ScanItem] = []
    for candidate in results.flatMap({ selectable($0.items) })
        .sorted(by: { $0.url.path.count < $1.url.path.count }) {
        let path = candidate.url.path
        let covered = items.contains { path == $0.url.path || path.hasPrefix($0.url.path + "/") }
        if !covered { items.append(candidate) }
    }
    guard !items.isEmpty else { print("\nNothing selectable to remove."); return }

    let mode: RemovalMode = hardDelete ? .permanent : .trash
    let total = DiskSize.format(items.reduce(0) { $0 + max(0, $1.size) })
    let verb = mode == .trash ? "Move to Trash" : Style.red("PERMANENTLY DELETE")

    guard confirm("\(verb) \(items.count) items (\(total))?") else {
        print("Cancelled. Nothing was removed.")
        return
    }

    do {
        let report = try Remover().remove(items, mode: mode)
        print("\n\(Style.green("Freed \(DiskSize.format(report.freedBytes))")) "
              + "· \(report.outcomes.filter(\.succeeded).count) removed")
        if mode == .trash { print(Style.dim("Everything is in the Trash and can be put back.")) }
        for failure in report.failures {
            print("  \(Style.red("failed")) \(abbreviate(URL(fileURLWithPath: failure.path))): \(failure.error ?? "")")
        }
        for refusal in report.refused { print("  \(Style.yellow("refused")) \(refusal)") }
        print(Style.dim("Manifest: \(Remover.manifestDirectory.path)"))
    } catch {
        print(Style.red("Removal failed: \(error.localizedDescription)"))
    }
}

func warnIfNoFullDiskAccess() {
    guard !Environment.hasFullDiskAccess else { return }
    FileHandle.standardError.write(Data("""
    \(Style.yellow("No Full Disk Access."))
    Results will be incomplete — ~/Library/Containers and other protected paths are unreadable.
    Grant it to your terminal in System Settings › Privacy & Security › Full Disk Access.

    """.utf8))
}

// MARK: - Commands

func run() async {
    switch command {
    case "apps":
        let apps = AppInventory.all()
        print(Style.bold("\(apps.count) applications"))
        for app in apps {
            print("  \(app.name.padded(to: 34)) \(Style.dim(app.bundleID))")
        }

    case "uninstall":
        guard positional.count > 1 else {
            print("Usage: sweep uninstall <app name or path> [--remove] [--all]"); exit(1)
        }
        guard let app = AppInventory.resolve(positional[1]) else {
            print(Style.red("No app matching '\(positional[1])'. Try: sweep apps")); exit(1)
        }
        guard !app.isSystemApp else {
            print(Style.red("\(app.name) is an Apple system app. Sweep will not remove it.")); exit(1)
        }
        warnIfNoFullDiskAccess()
        print("\(Style.cyan(app.name)) \(app.version.map { "v\($0)" } ?? "") \(Style.dim(app.bundleID))")

        let result = await UninstallScanner(app: app).scan()
        if asJSON { emitJSON([result]); return }
        present(result)
        if shouldRemove { performRemoval([result]) }
        else { print("\n\(Style.dim("Dry run. Add --remove to move these to the Trash."))") }

    case "orphans", "junk", "dev", "scan":
        warnIfNoFullDiskAccess()
        let scanners: [any Scanning] = switch command {
        case "orphans": [OrphanScanner()]
        case "junk":    [JunkScanner()]
        case "dev":     [DevJunkScanner()]
        default:        [JunkScanner(), DevJunkScanner(), OrphanScanner()]
        }
        var results: [ScanResult] = []
        for scanner in scanners {
            if !asJSON { FileHandle.standardError.write(Data("scanning \(scanner.title)…\r".utf8)) }
            results.append(await scanner.scan())
        }
        if asJSON { emitJSON(results); return }
        results.forEach(present)

        let grand = results.reduce(0) { $0 + $1.totalSize }
        print("\n\(Style.bold("Total: \(DiskSize.format(grand))"))")
        if shouldRemove { performRemoval(results) }
        else { print(Style.dim("Dry run. Add --remove to move these to the Trash.")) }

    case "doctor":
        let fda = Environment.hasFullDiskAccess
        print("Full Disk Access  \(fda ? Style.green("granted") : Style.red("not granted"))")
        print("Running as root   \(Environment.isRoot ? Style.yellow("yes") : "no")")
        print("Applications      \(AppInventory.all().count)")
        print("Leftover paths    \(LeftoverLocations.userDomain.count) user · \(LeftoverLocations.systemDomain.count) system")
        if !fda { print("\nGrant access: open \"\(Environment.fullDiskAccessSettingsURL.absoluteString)\"") }

    default:
        print("""
        \(Style.bold("sweep")) — uninstall apps completely, and clear what other apps left behind

        \(Style.bold("COMMANDS"))
          apps                      List installed applications
          uninstall <app>           Find everything belonging to an app
          orphans                   Data left by apps that are already gone
          junk                      Caches, logs, Trash, broken launch items
          dev                       Xcode build products and toolchain caches
          scan                      junk + dev + orphans
          doctor                    Check Full Disk Access and configuration

        \(Style.bold("FLAGS"))
          --remove                  Actually remove (default is a dry run)
          --all                     Include likely and fuzzy matches, not just exact
          --hard                    Permanent delete instead of Trash (blocked for user data)
          --yes                     Skip the confirmation prompt
          --json                    Machine-readable output

        \(Style.dim("Everything is a dry run until you pass --remove, and everything goes"))
        \(Style.dim("to the Trash unless you pass --hard."))
        """)
    }
}

await run()
