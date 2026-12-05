import Foundation

/// Recorre ~/Library (i poques carpetes d'eines) i classifica el que troba. Només llegeix: no esborra res.
final class Scanner {
    private let apps: InstalledApps
    private let fm = FileManager.default
    private let library: URL
    private let home: URL
    private let ownID = (Bundle.main.bundleIdentifier ?? "io.github.arnaumas27.neteja").lowercased()
    var progress: (String) -> Void = { _ in }

    private struct Location {
        let folder: String
        let label: String
    }

    private let locations: [Location] = [
        Location(folder: "Application Support", label: "Application Support"),
        Location(folder: "Caches", label: L("Memòria cau")),
        Location(folder: "Preferences", label: L("Preferències")),
        Location(folder: "Preferences/ByHost", label: L("Preferències")),
        Location(folder: "Containers", label: L("Contenidors")),
        Location(folder: "Group Containers", label: L("Contenidors de grup")),
        Location(folder: "Saved Application State", label: L("Estat desat")),
        Location(folder: "HTTPStorages", label: L("Dades web")),
        Location(folder: "WebKit", label: "WebKit"),
        Location(folder: "Cookies", label: L("Galetes")),
        Location(folder: "Application Scripts", label: L("Scripts d'app"))
    ]

    init(apps: InstalledApps) {
        self.apps = apps
        home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        library = home.appendingPathComponent("Library", isDirectory: true)
    }

    func scanAll() -> [CleanItem] {
        var found: [CleanItem] = []
        progress(L("Buscant residus d'apps desinstal·lades…"))
        found += scanLibraryLocations()
        progress(L("Revisant els agents d'inici…"))
        found += scanLaunchAgents()
        progress(L("Revisant els registres…"))
        found += scanLogs()
        progress(L("Revisant les eines de desenvolupament…"))
        found += scanDeveloper()
        // Baixades no es revisa a l'inici: macOS demanaria permís. Només quan l'usuari ho demana (scanDownloads).
        progress(L("Revisant navegadors, Mail i còpies de l'iPhone…"))
        found += scanBrowsers()
        found += scanMailDownloads()
        found += scanDeviceBackups()
        progress(L("Calculant mides…"))
        found = computeSizes(found)
        return found.filter { $0.size > 0 || $0.category == .leftovers || $0.category == .backups }
    }

    // MARK: - ~/Library

    private func children(of url: URL) -> [URL] {
        (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [])) ?? []
    }

    private func scanLibraryLocations() -> [CleanItem] {
        var out: [CleanItem] = []
        for loc in locations {
            let base = library.appendingPathComponent(loc.folder, isDirectory: true)
            for url in children(of: base) {
                let name = url.lastPathComponent
                if name.hasPrefix(".") { continue }
                if loc.folder == "Preferences" && name == "ByHost" { continue }
                if let item = classify(url: url, location: loc) { out.append(item) }
            }
        }
        return out
    }

    private func classify(url: URL, location loc: Location) -> CleanItem? {
        let isCaches = loc.folder == "Caches"
        let allowNames = loc.folder == "Application Support" || isCaches

        switch Identity.identify(url.lastPathComponent, allowNames: allowNames) {
        case .ignore:
            return nil

        case .bundleID(let id):
            let lower = id.lowercased()
            if lower == ownID || lower.hasPrefix(ownID + ".") { return nil }
            if apps.owns(identifier: id) {
                // L'app hi és: només en netegem la memòria cau.
                guard isCaches else { return nil }
                let running = apps.isRunning(identifier: id)
                return CleanItem(url: url, location: loc.label, groupKey: Identity.groupKey(for: id),
                                 groupName: Identity.prettyName(for: id), category: .caches, confidence: .safe,
                                 note: running ? L("L'app està oberta. Tanca-la abans de netejar-ne la memòria cau.") : nil,
                                 ownerID: id, inUse: running)
            }
            let review = apps.vendorHasApps(identifier: id) || Identity.isReviewVendor(id)
            let note = review
                ? L("El mateix fabricant té altres apps o eines instal·lades (%@). Comprova que no sigui d'una app que encara fas servir.", id)
                : L("No hi ha cap app instal·lada amb l'identificador %@.", id)
            return CleanItem(url: url, location: loc.label, groupKey: Identity.groupKey(for: id),
                             groupName: Identity.prettyName(for: id), category: .leftovers,
                             confidence: review ? .review : .safe, note: note, ownerID: id)

        case .name(let name):
            let key = "name:" + Identity.normalize(name)
            if isCaches {
                return CleanItem(url: url, location: loc.label, groupKey: key, groupName: name,
                                 category: .caches, confidence: .safe, note: nil)
            }
            if apps.matches(name: name) { return nil }
            return CleanItem(url: url, location: loc.label, groupKey: key, groupName: name,
                             category: .leftovers, confidence: .review,
                             note: L("Identificat només pel nom de la carpeta: no hi ha cap app instal·lada que es digui «%@».", name))
        }
    }

    // MARK: - Agents d'inici

    private func scanLaunchAgents() -> [CleanItem] {
        var out: [CleanItem] = []
        for url in children(of: library.appendingPathComponent("LaunchAgents")) where url.pathExtension == "plist" {
            let fileName = url.deletingPathExtension().lastPathComponent
            let dict = NSDictionary(contentsOf: url) as? [String: Any]
            let label = (dict?["Label"] as? String) ?? fileName
            if Identity.isApple(label) || Identity.isApple(fileName) { continue }
            let id = Identity.bundleID(from: label)
            let key = id.map(Identity.groupKey(for:)) ?? "name:" + Identity.normalize(label)
            let name = id.map(Identity.prettyName(for:)) ?? label

            if let dict, let program = LaunchAgentInfo.program(dict) {
                guard program.hasPrefix("/"), !fm.fileExists(atPath: program) else { continue }
                out.append(CleanItem(url: url, location: L("Agents d'inici"), groupKey: key, groupName: name,
                                     category: .leftovers, confidence: .safe,
                                     note: L("Agent d'inici que apunta a un programa que ja no existeix: %@", program), ownerID: id))
            } else if let id, !apps.owns(identifier: id) {
                out.append(CleanItem(url: url, location: L("Agents d'inici"), groupKey: key, groupName: name,
                                     category: .leftovers, confidence: .review,
                                     note: L("Agent d'inici d'una app que no està instal·lada."), ownerID: id))
            }
        }
        return out
    }

    // MARK: - Registres

    private func scanLogs() -> [CleanItem] {
        var out: [CleanItem] = []
        for url in children(of: library.appendingPathComponent("Logs")) {
            let name = url.lastPathComponent
            if name.hasPrefix(".") || Identity.isApple(name) { continue }
            let base = (name as NSString).deletingPathExtension
            let key: String
            let groupName: String
            if let id = Identity.bundleID(from: base) {
                key = Identity.groupKey(for: id)
                groupName = Identity.prettyName(for: id)
            } else {
                key = "name:" + Identity.normalize(base)
                groupName = name == "DiagnosticReports" ? L("Informes d'errors") : base
            }
            out.append(CleanItem(url: url, location: L("Registres"), groupKey: key, groupName: groupName,
                                 category: .logs, confidence: .safe, note: nil))
        }
        return out
    }

    // MARK: - Desenvolupament

    private func scanDeveloper() -> [CleanItem] {
        let entries: [(String, String, Confidence, String?)] = [
            ("Library/Developer/Xcode/DerivedData", "Xcode · DerivedData", .safe, L("Es torna a generar en compilar.")),
            ("Library/Developer/Xcode/iOS DeviceSupport", L("Xcode · Suport per a iPhone"), .safe, L("Es torna a baixar en connectar un dispositiu.")),
            ("Library/Developer/Xcode/watchOS DeviceSupport", L("Xcode · Suport per a Apple Watch"), .safe, nil),
            ("Library/Developer/Xcode/Archives", L("Xcode · Arxius de publicació"), .review, L("Conté les compilacions que has publicat.")),
            ("Library/Developer/CoreSimulator/Caches", L("Simuladors · Memòria cau"), .safe, nil),
            (".npm/_cacache", L("npm · Memòria cau"), .safe, nil),
            (".gradle/caches", L("Gradle · Memòria cau"), .safe, nil)
        ]
        return entries.compactMap { rel, title, confidence, note in
            let url = home.appendingPathComponent(rel, isDirectory: true)
            guard fm.fileExists(atPath: url.path) else { return nil }
            return CleanItem(url: url, location: L("Desenvolupament"), groupKey: rel, groupName: title,
                             category: .developer, confidence: confidence, note: note)
        }
    }

    // MARK: - Instal·ladors a Baixades

    func scanDownloads() -> [CleanItem] { computeSizes(scanInstallers()) }

    private func scanInstallers() -> [CleanItem] {
        let downloads = home.appendingPathComponent("Downloads", isDirectory: true)
        var out: [CleanItem] = []
        for url in children(of: downloads) {
            let ext = url.pathExtension.lowercased()
            let name = url.lastPathComponent
            guard !name.hasPrefix(".") else { continue }
            var isInstaller = ["dmg", "pkg", "mpkg", "xip"].contains(ext)
            if ext == "zip", !isInstaller {
                // Només els .zip que contenen una app.
                let listing = Shell.run("/usr/bin/zipinfo", ["-1", url.path]).stdout
                isInstaller = listing.split(separator: "\n").prefix(400).contains { $0.contains(".app/") && !$0.hasPrefix("__MACOSX") }
            }
            guard isInstaller else { continue }
            let base = url.deletingPathExtension().lastPathComponent
            let installed = apps.matches(name: base)
            out.append(CleanItem(url: url, location: L("Baixades"), groupKey: "installer:" + name, groupName: name,
                                 category: .installers, confidence: .safe,
                                 note: installed ? L("Ja tens l'app instal·lada: l'instal·lador no cal.") : L("Instal·lador baixat. Si ja has instal·lat l'app, no el necessites.")))
        }
        return out
    }

    // MARK: - Navegadors

    private func scanBrowsers() -> [CleanItem] {
        let browsers: [(name: String, id: String, folder: String)] = [
            ("Google Chrome", "com.google.Chrome", "Google/Chrome"),
            ("Brave", "com.brave.Browser", "BraveSoftware/Brave-Browser"),
            ("Microsoft Edge", "com.microsoft.edgemac", "Microsoft Edge"),
            ("Arc", "company.thebrowser.Browser", "Arc/User Data"),
            ("Vivaldi", "com.vivaldi.Vivaldi", "Vivaldi")
        ]
        let cacheFolders = ["Cache", "Code Cache", "GPUCache", "DawnGraphiteCache", "DawnWebGPUCache", "GrShaderCache", "ShaderCache"]
        var out: [CleanItem] = []
        for browser in browsers where apps.owns(identifier: browser.id) {
            let running = apps.isRunning(identifier: browser.id)
            let root = library.appendingPathComponent("Application Support/" + browser.folder, isDirectory: true)
            var dirs = [root]
            for profile in children(of: root) {
                let name = profile.lastPathComponent
                if name == "Default" || name.hasPrefix("Profile ") || name == "Guest Profile" || name == "System Profile" {
                    dirs.append(profile)
                }
            }
            for dir in dirs {
                for cache in cacheFolders {
                    let url = dir.appendingPathComponent(cache, isDirectory: true)
                    guard fm.fileExists(atPath: url.path) else { continue }
                    let profileName = dir == root ? L("General") : dir.lastPathComponent
                    out.append(CleanItem(url: url, location: "\(profileName) · \(cache)", groupKey: "browser:" + browser.id,
                                         groupName: browser.name, category: .browsers, confidence: .safe,
                                         note: running ? L("%@ està obert. Tanca'l abans de netejar-ne la memòria cau.", browser.name) : nil,
                                         ownerID: browser.id, inUse: running))
                }
            }
        }
        return out
    }

    // MARK: - Adjunts de Mail

    private func scanMailDownloads() -> [CleanItem] {
        let dir = library.appendingPathComponent("Containers/com.apple.mail/Data/Library/Mail Downloads", isDirectory: true)
        let running = apps.isRunning(identifier: "com.apple.mail")
        return children(of: dir).filter { !$0.lastPathComponent.hasPrefix(".") }.map { url in
            CleanItem(url: url, location: "Mail Downloads", groupKey: "mail-downloads", groupName: L("Adjunts oberts des de Mail"),
                      category: .mail, confidence: .safe,
                      note: L("Còpia temporal d'un adjunt. El correu original el conserva."), inUse: running)
        }
    }

    // MARK: - Còpies d'iPhone i iPad

    private func scanDeviceBackups() -> [CleanItem] {
        let dir = library.appendingPathComponent("Application Support/MobileSync/Backup", isDirectory: true)
        let formatter = DateFormatter()
        formatter.locale = AppLocale.current
        formatter.dateStyle = .medium
        return children(of: dir).filter { !$0.lastPathComponent.hasPrefix(".") }.map { url in
            let info = NSDictionary(contentsOf: url.appendingPathComponent("Info.plist")) as? [String: Any]
            let device = (info?["Device Name"] as? String) ?? (info?["Display Name"] as? String) ?? L("Dispositiu desconegut")
            let product = info?["Product Type"] as? String
            let date = (info?["Last Backup Date"] as? Date).map { formatter.string(from: $0) }
            let title = [device, date.map { L("còpia del %@", $0) }].compactMap { $0 }.joined(separator: " · ")
            return CleanItem(url: url, location: product ?? L("Còpia de seguretat"), groupKey: "backup:" + url.lastPathComponent,
                             groupName: title, category: .backups, confidence: .review,
                             note: L("Còpia de seguretat de %@. Abans d'esborrar-la, comprova que tens una còpia a iCloud o que ja no la necessites.", device))
        }
    }

    // MARK: - Mides

    private func computeSizes(_ items: [CleanItem]) -> [CleanItem] {
        var result = items
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: items.count) { i in
            let size = FileSizer.allocatedSize(of: items[i].url)
            lock.lock()
            result[i].size = size
            lock.unlock()
        }
        return result
    }
}
