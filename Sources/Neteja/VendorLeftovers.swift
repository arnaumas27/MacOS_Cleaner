import Foundation
import SwiftUI

/// «Restes profundes»: tot el que deixa un fabricant quan ja no en tens cap app (Adobe / Creative Cloud…).
/// Les dades de cada fabricant són aquí, i per afegir-ne un altre n'hi ha prou amb un `VendorProfile` nou.
struct VendorProfile: Identifiable, Hashable {
    let id: String
    let name: String
    /// Prefixos d'identificador (en minúscules) de les apps del fabricant.
    let bundlePrefixes: [String]
    /// Textos (en minúscules) que, si apareixen al nom d'una carpeta o fitxer de ~/Library, el fan del fabricant.
    let nameMatches: [String]
    /// Carpetes de ~/Library que es mostren element per element (perquè n'hi pot haver de l'usuari).
    let expandedUserFolders: [String]
    /// Noms (dins de les carpetes anteriors) que poden tenir dades teves: es marquen «Revisa».
    let reviewNames: [String]
    /// Camins del sistema (es pot fer servir * al final del nom). Cal contrasenya d'administrador.
    let systemPaths: [String]
    /// Carpetes del sistema que es mostren element per element.
    let expandedSystemFolders: [String]
    /// Processos que cal aturar abans de moure res.
    let processes: [String]
    /// Expressió regular (sense distingir majúscules) dels registres d'instal·lació (pkgutil).
    let receiptPattern: String

    static let adobe = VendorProfile(
        id: "adobe",
        name: "Adobe / Creative Cloud",
        bundlePrefixes: ["com.adobe."],
        nameMatches: ["adobe", "com.adobe", "ccxprocess", "coresync", "creative cloud", "jq525l2mzd"],
        expandedUserFolders: ["Application Support/Adobe", "Application Support/Adobe/CameraRaw"],
        reviewNames: ["Lightroom", "Settings", "Defaults", "Creative Cloud Libraries"],
        systemPaths: [
            "/Library/Application Support/regid.1986-12.com.adobe",
            "/Library/Preferences/com.adobe.*",
            "/Library/LaunchAgents/com.adobe.*",
            "/Library/LaunchDaemons/com.adobe.*",
            "/Library/PrivilegedHelperTools/com.adobe.*",
            "/Library/Logs/Adobe*",
            "/Library/Internet Plug-Ins/Adobe*",
            "/Library/Frameworks/Adobe*",
            "/Library/Caches/com.adobe.*",
            "/Library/PDF Services/Save as Adobe PDF.app",
            "/Users/Shared/Adobe"
        ],
        expandedSystemFolders: ["/Library/Application Support/Adobe"],
        processes: ["Creative Cloud", "CCXProcess", "CCLibrary", "AdobeIPCBroker", "Core Sync", "ACCFinderSync",
                    "AdobeCRDaemon", "AGSService", "AGMService", "Adobe Desktop Service", "AdobeUpdateDaemon",
                    "Adobe Crash Reporter", "LogTransport"],
        receiptPattern: "^com\\.adobe\\."
    )

    static let all: [VendorProfile] = [.adobe]
}

struct VendorItem: Identifiable, Hashable {
    let url: URL
    var id: URL { url }
    let size: Int64
    let needsAdmin: Bool
    let review: Bool
    /// Motiu pel qual la protecció de fotos no el deixa moure (nil si es pot moure).
    let blocked: String?

    var displayPath: String { url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
}

struct VendorScan {
    let profile: VendorProfile
    var items: [VendorItem] = []
    var receipts: [String] = []
    var running: [String] = []
    var total: Int64 { items.filter { $0.blocked == nil }.reduce(0) { $0 + $1.size } }
}

enum VendorLeftovers {
    private static let home = NSHomeDirectory()
    private static let fm = FileManager.default

    /// Hi ha alguna app del fabricant instal·lada? (si n'hi ha, no s'ofereix res)
    static func isInstalled(_ profile: VendorProfile) -> Bool {
        let roots = ["/Applications", home + "/Applications"]
        var candidates: [URL] = []
        for root in roots {
            let top = (try? fm.contentsOfDirectory(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil)) ?? []
            for url in top {
                if url.pathExtension == "app" { candidates.append(url) }
                else if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    candidates += ((try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "app" }
                }
            }
        }
        return candidates.contains { app in
            let name = app.lastPathComponent.lowercased()
            if profile.nameMatches.contains(where: { name.contains($0) }) { return true }
            let id = (Bundle(url: app)?.bundleIdentifier ?? "").lowercased()
            return profile.bundlePrefixes.contains { id.hasPrefix($0) }
        }
    }

    /// Excepció acotada a la protecció de fotos: les carpetes de programa del fabricant a /Library/Application Support
    /// (per exemple, /Library/Application Support/Adobe) porten imatges de la seva pròpia interfície, no fotos teves.
    /// Mai s'aplica a res de la carpeta d'inici, ni a Imatges, ni a cap fototeca.
    static func photoCheck(_ url: URL, _ profile: VendorProfile) -> String? {
        let path = url.standardizedFileURL.path
        let isVendorProgramFolder = profile.expandedSystemFolders.contains { folder in
            folder.hasPrefix("/Library/Application Support/") && path.hasPrefix(folder + "/")
        }
        if isVendorProgramFolder, !path.contains("/../"), !path.hasPrefix(home),
           !PhotoGuard.isProtected(url) {
            return nil
        }
        return PhotoGuard.check(url)
    }

    private static func matches(_ name: String, _ profile: VendorProfile) -> Bool {
        let lower = name.lowercased()
        return profile.nameMatches.contains { lower.contains($0) }
    }

    private static func children(_ path: String) -> [URL] {
        ((try? fm.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") }
    }

    /// Expandeix un camí amb un * al final del nom.
    private static func glob(_ pattern: String) -> [URL] {
        guard pattern.hasSuffix("*") else {
            return fm.fileExists(atPath: pattern) ? [URL(fileURLWithPath: pattern)] : []
        }
        let dir = (pattern as NSString).deletingLastPathComponent
        let prefix = String((pattern as NSString).lastPathComponent.dropLast()).lowercased()
        return children(dir).filter { $0.lastPathComponent.lowercased().hasPrefix(prefix) }
    }

    /// Només llegeix: no mou ni atura res.
    static func scan(_ profile: VendorProfile) -> VendorScan {
        var scan = VendorScan(profile: profile)
        var urls: [(URL, Bool, Bool)] = []   // (camí, admin, revisa)

        // ~/Library
        let library = home + "/Library/"
        let userFolders = ["Application Support", "Caches", "Preferences", "Preferences/ByHost", "Logs", "LaunchAgents",
                           "Saved Application State", "HTTPStorages", "Containers", "Group Containers", "Cookies",
                           "WebKit", "Application Scripts"]
        let expanded = Set(profile.expandedUserFolders.map { library + $0 })
        func addUser(_ url: URL) {
            if expanded.contains(url.path) {
                for child in children(url.path) { addUser(child) }
            } else {
                urls.append((url, false, profile.reviewNames.contains(url.lastPathComponent)))
            }
        }
        for folder in userFolders {
            for url in children(library + folder) where matches(url.lastPathComponent, profile) { addUser(url) }
        }
        // ~/Documents/Adobe pot tenir fitxers teus: sempre «Revisa».
        for name in ["Adobe"] where fm.fileExists(atPath: home + "/Documents/" + name) {
            urls.append((URL(fileURLWithPath: home + "/Documents/" + name), false, true))
        }

        // Sistema
        for folder in profile.expandedSystemFolders {
            for child in children(folder) { urls.append((child, true, false)) }
        }
        for pattern in profile.systemPaths {
            for url in glob(pattern) { urls.append((url, !url.path.hasPrefix("/Users/Shared/"), false)) }
        }

        // Mides i protecció de fotos, en paral·lel.
        var items = [VendorItem?](repeating: nil, count: urls.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: urls.count) { i in
            let (url, admin, review) = urls[i]
            let item = VendorItem(url: url, size: FileSizer.allocatedSize(of: url), needsAdmin: admin,
                                  review: review, blocked: photoCheck(url, profile))
            lock.lock(); items[i] = item; lock.unlock()
        }
        scan.items = items.compactMap { $0 }.sorted { $0.size > $1.size }

        let pkgs = Shell.run("/usr/sbin/pkgutil", ["--pkgs"]).stdout.split(separator: "\n").map(String.init)
        scan.receipts = pkgs.filter { $0.range(of: profile.receiptPattern, options: [.regularExpression, .caseInsensitive]) != nil }

        let ps = Shell.run("/bin/ps", ["-axo", "comm="]).stdout.split(separator: "\n").map { ($0 as NSString).lastPathComponent }
        scan.running = Array(Set(ps.filter { profile.processes.contains($0) })).sorted()
        return scan
    }

    struct Outcome { var moved = 0; var freed: Int64 = 0; var failures: [String] = []; var forgotten = 0 }

    /// Atura els processos i serveis del fabricant, mou a la paperera el que s'ha triat i oblida els registres.
    /// Tot el que és del sistema es fa amb una sola ordre d'administrador (macOS demana la contrasenya).
    static func remove(_ items: [VendorItem], receipts: [String], profile: VendorProfile) -> Outcome {
        var outcome = Outcome()
        let uid = getuid()
        let trash = home + "/.Trash"

        // 1. Processos de l'usuari.
        for name in profile.processes {
            _ = Shell.run("/usr/bin/pkill", ["-x", name])
        }

        // 2. Elements de l'usuari: directament a la paperera.
        for item in items where !item.needsAdmin {
            guard item.blocked == nil, photoCheck(item.url, profile) == nil,
                  item.url.path.hasPrefix(home + "/Library/") || item.url.path.hasPrefix(home + "/Documents/") else {
                outcome.failures.append(L("%@: ubicació protegida", item.displayPath)); continue
            }
            if item.url.path.hasPrefix(home + "/Library/LaunchAgents/") {
                _ = Shell.run("/bin/launchctl", ["bootout", "gui/\(uid)", item.url.path])
            }
            do {
                try fm.trashItem(at: item.url, resultingItemURL: nil)
                outcome.moved += 1; outcome.freed += item.size
            } catch {
                outcome.failures.append("\(item.displayPath): \(error.localizedDescription)")
            }
        }

        // 3. Elements del sistema i registres: una sola ordre d'administrador.
        let system = items.filter { $0.needsAdmin && $0.blocked == nil && photoCheck($0.url, profile) == nil }
        guard !system.isEmpty || !receipts.isEmpty else { return outcome }
        var commands: [String] = []
        for name in profile.processes {
            commands.append("/usr/bin/pkill -x \(Shell.quote(name)) 2>/dev/null")
        }
        let stamp = Int(Date().timeIntervalSince1970)
        for (i, item) in system.enumerated() {
            let path = item.url.path
            guard path.hasPrefix("/Library/") || path.hasPrefix("/Users/Shared/"), !path.contains("/../") else { continue }
            if path.hasPrefix("/Library/LaunchDaemons/") {
                commands.append("/bin/launchctl bootout system \(Shell.quote(path)) 2>/dev/null")
            } else if path.hasPrefix("/Library/LaunchAgents/") {
                commands.append("/bin/launchctl bootout gui/\(uid) \(Shell.quote(path)) 2>/dev/null")
            }
            let dest = trash + "/\(item.url.lastPathComponent) (\(profile.id) \(stamp)-\(i))"
            commands.append("/bin/mv \(Shell.quote(path)) \(Shell.quote(dest)) && /usr/sbin/chown -R \(uid) \(Shell.quote(dest))")
        }
        for receipt in receipts where receipt.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil {
            commands.append("/usr/sbin/pkgutil --forget \(Shell.quote(receipt)) >/dev/null 2>&1")
        }
        commands.append("true")
        let result = Shell.runAsAdmin(commands.joined(separator: "; "))
        if result.status != 0 {
            outcome.failures.append(result.combined.isEmpty ? L("no s'ha pogut moure") : result.combined)
            return outcome
        }
        for item in system {
            if fm.fileExists(atPath: item.url.path) {
                outcome.failures.append(L("%@: no s'ha pogut moure a la paperera", item.displayPath))
            } else {
                outcome.moved += 1; outcome.freed += item.size
            }
        }
        let left = Set(Shell.run("/usr/sbin/pkgutil", ["--pkgs"]).stdout.split(separator: "\n").map(String.init))
        outcome.forgotten = receipts.filter { !left.contains($0) }.count
        return outcome
    }
}

@MainActor
final class VendorLeftoversModel: ObservableObject {
    @Published private(set) var scans: [String: VendorScan] = [:]
    @Published private(set) var available: [VendorProfile] = []
    @Published var selection = Set<URL>()
    @Published var forgetReceipts = true
    @Published private(set) var isScanning = false
    @Published private(set) var isWorking = false
    @Published var message: String?

    /// Busca, en segon pla, els fabricants que no tenen cap app instal·lada però sí restes.
    func refresh() {
        guard !isScanning else { return }
        isScanning = true
        Task {
            let found = await background(.utility) { () -> [VendorScan] in
                VendorProfile.all.filter { !VendorLeftovers.isInstalled($0) }.map(VendorLeftovers.scan)
                    .filter { !$0.items.isEmpty || !$0.receipts.isEmpty }
            }
            scans = Dictionary(uniqueKeysWithValues: found.map { ($0.profile.id, $0) })
            available = found.map(\.profile)
            selection = Set(found.flatMap { $0.items.filter { !$0.review && $0.blocked == nil }.map(\.url) })
            isScanning = false
        }
    }

    func selectedItems(_ profile: VendorProfile) -> [VendorItem] {
        (scans[profile.id]?.items ?? []).filter { selection.contains($0.url) && $0.blocked == nil }
    }

    func selectedSize(_ profile: VendorProfile) -> Int64 { selectedItems(profile).reduce(0) { $0 + $1.size } }

    func toggle(_ item: VendorItem) {
        guard item.blocked == nil else { return }
        if selection.contains(item.url) { selection.remove(item.url) } else { selection.insert(item.url) }
    }

    func remove(_ profile: VendorProfile) {
        guard !isWorking, let scan = scans[profile.id] else { return }
        let items = selectedItems(profile)
        let receipts = forgetReceipts ? scan.receipts : []
        isWorking = true
        Task {
            let outcome = await background { VendorLeftovers.remove(items, receipts: receipts, profile: profile) }
            var text = L("S'han mogut %@ a la paperera", outcome.freed.formattedBytes)
            if outcome.forgotten > 0 { text += " · " + P("%ld registre oblidat", "%ld registres oblidats", outcome.forgotten) }
            if !outcome.failures.isEmpty {
                text += "\n" + P("%ld element no s'ha pogut moure.", "%ld elements no s'han pogut moure.", outcome.failures.count)
                    + "\n" + outcome.failures.prefix(5).joined(separator: "\n")
            }
            message = text
            isWorking = false
            isScanning = false
            refresh()
        }
    }
}
