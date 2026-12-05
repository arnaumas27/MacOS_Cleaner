import SwiftUI
import AppKit

struct StartupItem: Identifiable, Hashable, Sendable {
    enum Scope: String, Sendable {
        case userAgent, systemAgent, systemDaemon

        var title: String {
            switch self {
            case .userAgent: return L("Agent de l'usuari")
            case .systemAgent: return L("Agent de tots els usuaris")
            case .systemDaemon: return L("Servei del sistema")
            }
        }

        var needsAdmin: Bool { self != .userAgent }
    }

    let url: URL
    var id: URL { url }
    let label: String
    let program: String?
    let programExists: Bool
    let scope: Scope
    var isLoaded: Bool
    let runAtLoad: Bool
    let keepAlive: Bool

    /// L'agent apunta a un programa que ja no hi és: és una resta d'una app desinstal·lada.
    var isOrphan: Bool { program != nil && !programExists }

    var ownerName: String {
        if let program, let range = program.range(of: ".app/") {
            return ((String(program[..<range.lowerBound]) + ".app") as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")
        }
        if let id = Identity.bundleID(from: label) { return Identity.prettyName(for: id) }
        return label
    }

    var appURL: URL? {
        guard let program, let range = program.range(of: ".app/") else { return nil }
        let path = String(program[..<range.lowerBound]) + ".app"
        return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
    }
}

enum StartupItems {
    private static let fm = FileManager.default
    static let stagingDir = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/Application Support/Neteja/Desactivats", isDirectory: true)

    static func list() -> [StartupItem] {
        let userLoaded = loadedUserLabels()
        let dirs: [(String, StartupItem.Scope)] = [
            (NSHomeDirectory() + "/Library/LaunchAgents", .userAgent),
            ("/Library/LaunchAgents", .systemAgent),
            ("/Library/LaunchDaemons", .systemDaemon)
        ]
        var out: [StartupItem] = []
        for (dir, scope) in dirs {
            let urls = (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)) ?? []
            for url in urls where url.pathExtension == "plist" {
                let dict = NSDictionary(contentsOf: url) as? [String: Any]
                let label = (dict?["Label"] as? String) ?? url.deletingPathExtension().lastPathComponent
                if Identity.isApple(label) || Identity.isApple(url.lastPathComponent) { continue }
                let program = dict.flatMap { LaunchAgentInfo.program($0) }
                let exists = program.map { fm.fileExists(atPath: $0) } ?? true
                let loaded: Bool
                switch scope {
                case .systemDaemon:
                    loaded = Shell.run("/bin/launchctl", ["print", "system/\(label)"]).ok
                default:
                    loaded = userLoaded.contains(label)
                }
                let keepAlive: Bool
                if let b = dict?["KeepAlive"] as? Bool { keepAlive = b } else { keepAlive = dict?["KeepAlive"] != nil }
                out.append(StartupItem(url: url, label: label, program: program, programExists: exists, scope: scope,
                                       isLoaded: loaded, runAtLoad: dict?["RunAtLoad"] as? Bool ?? false, keepAlive: keepAlive))
            }
        }
        return out.sorted {
            if $0.isOrphan != $1.isOrphan { return $0.isOrphan }
            return $0.ownerName.localizedCaseInsensitiveCompare($1.ownerName) == .orderedAscending
        }
    }

    private static func loadedUserLabels() -> Set<String> {
        let output = Shell.run("/bin/launchctl", ["list"])
        var labels = Set<String>()
        for line in output.stdout.split(separator: "\n").dropFirst() {
            let parts = line.split(separator: "\t")
            if parts.count >= 3 { labels.insert(String(parts[2])) }
        }
        return labels
    }

    /// Atura l'element i mou el seu .plist a la paperera. Els de /Library demanen la contrasenya d'administrador.
    static func disable(_ item: StartupItem) -> (ok: Bool, message: String) {
        let path = item.url.path
        // Defensa: només fitxers .plist d'aquestes tres carpetes, mai d'Apple.
        let allowedDirs = [NSHomeDirectory() + "/Library/LaunchAgents", "/Library/LaunchAgents", "/Library/LaunchDaemons"]
        guard item.url.pathExtension == "plist", allowedDirs.contains(item.url.deletingLastPathComponent().path),
              !Identity.isApple(item.label), !Identity.isApple(item.url.lastPathComponent), !path.contains("/../"),
              PhotoGuard.check(item.url) == nil else {
            return (false, L("Ubicació protegida."))
        }
        let uid = getuid()
        switch item.scope {
        case .userAgent:
            _ = Shell.run("/bin/launchctl", ["bootout", "gui/\(uid)", path])
            do {
                try fm.trashItem(at: item.url, resultingItemURL: nil)
                return (true, L("%@ s'ha desactivat i el fitxer és a la paperera.", item.ownerName))
            } catch {
                return (false, L("S'ha aturat, però no s'ha pogut moure a la paperera: %@", error.localizedDescription))
            }
        case .systemAgent, .systemDaemon:
            try? fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            let staged = stagingDir.appendingPathComponent(item.url.lastPathComponent)
            try? fm.removeItem(at: staged)
            let domain = item.scope == .systemDaemon ? "system" : "gui/\(uid)"
            let command = [
                "/bin/launchctl bootout \(domain) \(Shell.quote(path)) 2>/dev/null",
                "/bin/mv -f \(Shell.quote(path)) \(Shell.quote(staged.path))",
                "/usr/sbin/chown \(uid) \(Shell.quote(staged.path))"
            ].joined(separator: "; ")
            let result = Shell.runAsAdmin(command)
            guard !fm.fileExists(atPath: path), fm.fileExists(atPath: staged.path) else {
                return (false, result.combined.isEmpty ? L("No s'ha pogut desactivar.") : result.combined)
            }
            do {
                try fm.trashItem(at: staged, resultingItemURL: nil)
                return (true, L("%@ s'ha desactivat i el fitxer és a la paperera.", item.ownerName))
            } catch {
                return (true, L("%@ s'ha desactivat. El fitxer s'ha desat a %@.", item.ownerName, staged.path))
            }
        }
    }

    static func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

@MainActor
final class StartupItemsModel: ObservableObject {
    @Published private(set) var items: [StartupItem] = []
    @Published private(set) var isLoading = false
    @Published private(set) var isWorking = false
    @Published var message: String?

    var orphanCount: Int { items.filter(\.isOrphan).count }

    func load() {
        guard !isLoading else { return }
        isLoading = true
        Task {
            items = await background(.userInitiated) { StartupItems.list() }
            isLoading = false
        }
    }

    func disable(_ item: StartupItem) {
        guard !isWorking else { return }
        isWorking = true
        Task {
            let result = await background { StartupItems.disable(item) }
            message = result.message
            isWorking = false
            if result.ok { withAnimation { items.removeAll { $0.url == item.url } } }
        }
    }
}
