import AppKit
import SwiftUI

struct AppEntry: Identifiable, Hashable, Sendable {
    let url: URL
    var id: URL { url }
    let name: String
    let bundleID: String
    let version: String?
    var size: Int64 = 0

    /// Les apps web de Safari ("Afegeix al Dock") porten un identificador com.apple.Safari.WebApp.<UUID>,
    /// però les crea l'usuari a ~/Applications: no són del sistema i es poden treure.
    var isSafariWebApp: Bool { bundleID.lowercased().hasPrefix("com.apple.safari.webapp.") }
    var isApple: Bool { !isSafariWebApp && Identity.isApple(bundleID) }
}

struct RelatedFile: Identifiable, Hashable, Sendable {
    let url: URL
    var id: URL { url }
    let location: String
    var size: Int64 = 0
    /// Contingut compartit a /Library (p. ex. sons de GarageBand): cal la contrasenya d'administrador.
    var needsAdmin = false
    /// Pot contenir feina de l'usuari (biblioteques d'iMovie o Final Cut): mai es preselecciona.
    var review = false

    var displayPath: String { url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
}

struct UninstallResult: Sendable {
    var appRemoved = false
    var freed: Int64 = 0
    var failures: [String] = []
}

/// Troba les apps desinstal·lables i els fitxers que han deixat a ~/Library. Criteri estricte: només
/// s'inclou el que porta exactament l'identificador de l'app (o un sub-identificador seu) o el seu nom exacte.
enum AppUninstaller {
    private static let fm = FileManager.default
    private static var home: String { NSHomeDirectory() }

    // MARK: - Llista d'apps

    static func listApps() -> [AppEntry] {
        var urls: [URL] = []
        for root in ["/Applications", home + "/Applications"] {
            collect(in: URL(fileURLWithPath: root, isDirectory: true), depth: 3, into: &urls)
        }
        urls += spotlightApps()

        let ownPath = Bundle.main.bundleURL.standardizedFileURL.path
        var seen = Set<String>()
        var apps: [AppEntry] = []
        for url in urls {
            let path = url.resolvingSymlinksInPath().standardizedFileURL.path
            guard seen.insert(path).inserted, path != ownPath, isListable(path),
                  let entry = entry(for: URL(fileURLWithPath: path, isDirectory: true)) else { continue }
            // Apps d'Apple: només les que es poden esborrar (iMovie, GarageBand, Pages…), mai les del sistema.
            if entry.isApple && !isRemovableApp(entry) { continue }
            apps.append(entry)
        }
        var sized = apps
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: apps.count) { i in
            let size = FileSizer.allocatedSize(of: apps[i].url)
            lock.lock(); sized[i].size = size; lock.unlock()
        }
        return sized.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Totes les apps que coneix Spotlight, estiguin on estiguin del disc intern.
    private static func spotlightApps() -> [URL] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        process.arguments = ["kMDItemContentType == 'com.apple.application-bundle'"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
            .split(separator: "\n")
            .map { URL(fileURLWithPath: String($0), isDirectory: true) }
    }

    /// Descarta apps del sistema, apps dins d'altres apps, la paperera, discs externs i còpies temporals.
    private static func isListable(_ path: String) -> Bool {
        guard path.hasSuffix(".app") else { return false }
        let inner = path.dropLast(4)
        if inner.contains(".app/") { return false }
        let blocked = ["/System/", "/Library/Apple/", "/Volumes/", "/private/", "/.Trash/", "/usr/", "/bin/", "/sbin/", "/opt/homebrew/Cellar/",
                       "/Library/Developer/", "/Library/Caches/", "/DerivedData/", "/Library/Containers/", "/Library/Group Containers/",
                       "/.neteja-build/", "/Neteja/build/"]
        if blocked.contains(where: { path.contains($0) }) { return false }
        if path.hasPrefix("/Library/") && !path.hasPrefix("/Library/Application Support/") { return false }
        return FileManager.default.fileExists(atPath: path)
    }

    private static func collect(in dir: URL, depth: Int, into apps: inout [URL]) {
        guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                         options: [.skipsHiddenFiles]) else { return }
        for child in children {
            let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            if child.pathExtension.lowercased() == "app" {
                apps.append(child)
            } else if values?.isSymbolicLink == true {
                continue
            } else if depth > 0, values?.isDirectory == true {
                collect(in: child, depth: depth - 1, into: &apps)
            }
        }
    }

    private static func info(of app: URL) -> [String: Any]? {
        for candidate in ["Contents/Info.plist", "WrappedBundle/Info.plist"] {
            if let d = NSDictionary(contentsOf: app.appendingPathComponent(candidate)) as? [String: Any] { return d }
        }
        // Apps d'iPhone/iPad: Wrapper/<Nom>.app/Info.plist
        let wrapper = app.appendingPathComponent("Wrapper")
        for inner in (try? fm.contentsOfDirectory(at: wrapper, includingPropertiesForKeys: nil)) ?? [] where inner.pathExtension == "app" {
            if let d = NSDictionary(contentsOf: inner.appendingPathComponent("Info.plist")) as? [String: Any] { return d }
        }
        return nil
    }

    private static func entry(for url: URL) -> AppEntry? {
        // Algunes apps antigues o fetes a mà no tenen identificador: les mostrem igualment.
        let info = info(of: url)
        let id = (info?["CFBundleIdentifier"] as? String) ?? ""
        return AppEntry(url: url, name: url.deletingPathExtension().lastPathComponent, bundleID: id,
                        version: info?["CFBundleShortVersionString"] as? String)
    }

    // MARK: - Fitxers relacionats

    private static let locations: [(String, String)] = [
        ("Application Support", "Application Support"), ("Caches", L("Memòria cau")), ("Preferences", L("Preferències")),
        ("Preferences/ByHost", L("Preferències")), ("Containers", L("Contenidors")), ("Group Containers", L("Contenidors de grup")),
        ("Saved Application State", L("Estat desat")), ("HTTPStorages", L("Dades web")), ("WebKit", "WebKit"),
        ("Cookies", L("Galetes")), ("Application Scripts", L("Scripts d'app")), ("Logs", L("Registres")), ("LaunchAgents", L("Agents d'inici"))
    ]
    private static let nameLocations: Set<String> = ["Application Support", "Caches", "Logs"]

    static func relatedFiles(for app: AppEntry, allApps: [AppEntry]) -> [RelatedFile] {
        // Dels fitxers d'Apple només s'ofereix el contingut gran i conegut d'algunes apps (llista tancada).
        if app.isApple { return appleExtras(for: app) }
        let appID = app.bundleID.lowercased()
        let otherIDs = allApps.filter { $0.url != app.url }.map { $0.bundleID.lowercased() }
        let appName = Identity.normalize(app.name)
        let nameIsUnique = appName.count >= 3 && !allApps.contains { $0.url != app.url && Identity.normalize($0.name) == appName }
        let library = URL(fileURLWithPath: home).appendingPathComponent("Library")

        func belongs(_ id: String) -> Bool {
            guard !appID.isEmpty else { return false }
            let l = id.lowercased()
            guard l == appID || l.hasPrefix(appID + ".") else { return false }
            // Si una altra app té un identificador més específic que hi encaixa, és seu (p. ex. Chrome vs Chrome Canary).
            return !otherIDs.contains { $0.count > appID.count && (l == $0 || l.hasPrefix($0 + ".")) }
        }

        var found: [RelatedFile] = []
        for (folder, label) in locations {
            let base = library.appendingPathComponent(folder, isDirectory: true)
            for url in (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? [] {
                let raw = url.lastPathComponent
                if raw.hasPrefix(".") || raw == "ByHost" || Identity.isApple(raw) { continue }
                var name = raw
                if ["plist", "savedstate", "binarycookies", "log"].contains(url.pathExtension.lowercased()) {
                    name = url.deletingPathExtension().lastPathComponent
                }
                var match = false
                if let id = Identity.bundleID(from: name) {
                    match = belongs(id)
                } else if nameLocations.contains(folder), nameIsUnique {
                    match = Identity.normalize(name) == appName
                }
                if !match, folder == "LaunchAgents",
                   let dict = NSDictionary(contentsOf: url) as? [String: Any],
                   let program = LaunchAgentInfo.program(dict) {
                    match = program.hasPrefix(app.url.path + "/")
                }
                if match { found.append(RelatedFile(url: url, location: label)) }
            }
        }
        // Serveis de launchd i ajudants privilegiats instal·lats a /Library: si es deixen, poden tornar a obrir
        // l'app (o el que en queda) a cada inici. Cal la contrasenya d'administrador.
        let jobs = AppServices.jobs(for: app)
        for job in jobs where job.kind != .userAgent {
            guard let plist = job.plist, !found.contains(where: { $0.url == plist }) else { continue }
            found.append(RelatedFile(url: plist, location: job.kind == .daemon ? L("Serveis del sistema (cal contrasenya)") : L("Agents d'inici (cal contrasenya)"),
                                     needsAdmin: true))
        }
        for tool in AppServices.helperTools(for: app, jobs: jobs) {
            found.append(RelatedFile(url: tool, location: L("Ajudants privilegiats (cal contrasenya)"), needsAdmin: true))
        }
        var sized = found
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: found.count) { i in
            let size = FileSizer.allocatedSize(of: found[i].url)
            lock.lock(); sized[i].size = size; lock.unlock()
        }
        return sized.sorted { $0.size > $1.size }
    }

    // MARK: - Contingut extra d'apps d'Apple

    /// Carpetes de /Library que es poden treure amb permís d'administrador. Llista tancada.
    static let adminRemovablePaths: Set<String> = [
        "/Library/Application Support/GarageBand",
        "/Library/Application Support/Logic",
        "/Library/Audio/Apple Loops/Apple"
    ]

    private static func appleExtras(for app: AppEntry) -> [RelatedFile] {
        let id = app.bundleID.lowercased()
        var found: [RelatedFile] = []
        if id.hasPrefix("com.apple.garageband") || id.hasPrefix("com.apple.logic") || id.hasPrefix("com.apple.mainstage") {
            // Si hi ha més d'una d'aquestes apps, el contingut és compartit: no es marca per defecte.
            let musicApps = ["/Applications/GarageBand.app", "/Applications/Logic Pro.app", "/Applications/Logic Pro X.app", "/Applications/MainStage.app"]
            let shared = musicApps.filter { fm.fileExists(atPath: $0) }.count > 1
            for path in adminRemovablePaths.sorted() where fm.fileExists(atPath: path) {
                found.append(RelatedFile(url: URL(fileURLWithPath: path), location: L("Sons i instruments (cal contrasenya)"),
                                         needsAdmin: true, review: shared))
            }
        }
        // Les biblioteques d'iMovie i Final Cut (i qualsevol cosa de ~/Movies o ~/Pictures) no s'ofereixen mai:
        // contenen fotos i vídeos de l'usuari.
        var sized = found
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: found.count) { i in
            let size = FileSizer.allocatedSize(of: found[i].url)
            lock.lock(); sized[i].size = size; lock.unlock()
        }
        return sized.sorted { $0.size > $1.size }
    }

    /// Mou a la paperera carpetes de /Library de la llista tancada, amb un sol diàleg de contrasenya.
    private static func trashWithAdmin(_ files: [RelatedFile], into result: inout UninstallResult) {
        var targets: [RelatedFile] = []
        for file in files where adminRemovablePaths.contains(file.url.standardizedFileURL.path) || AppServices.isAdminServiceFile(file.url) {
            if let reason = PhotoGuard.check(file.url) {
                result.failures.append(L("%@: no es toca perquè %@", file.displayPath, reason))
            } else {
                targets.append(file)
            }
        }
        guard !targets.isEmpty else { return }
        let staging = StartupItems.stagingDir.appendingPathComponent("Apple", isDirectory: true)
        try? fm.createDirectory(at: staging, withIntermediateDirectories: true)
        let uid = getuid()
        // Primer es treuen de launchd els serveis que es mouran, perquè no tornin a obrir res.
        let services = targets.compactMap { AppServices.job(at: $0.url) }
        var commands: [String] = services.isEmpty ? [] : [AppServices.adminStopCommand(jobs: services, processes: [])]
        var moves: [(RelatedFile, URL)] = []
        for (i, file) in targets.enumerated() {
            let dest = staging.appendingPathComponent("\(i)-" + file.url.lastPathComponent)
            try? fm.removeItem(at: dest)
            commands.append("/bin/mv \(Shell.quote(file.url.path)) \(Shell.quote(dest.path)) && /usr/sbin/chown -R \(uid) \(Shell.quote(dest.path))")
            moves.append((file, dest))
        }
        let output = Shell.runAsAdmin(commands.joined(separator: "; "))
        for (file, dest) in moves {
            let movedHere = (try? fm.attributesOfItem(atPath: dest.path)) != nil
            let stillThere = (try? fm.attributesOfItem(atPath: file.url.path)) != nil
            if movedHere, !stillThere {
                if (try? fm.trashItem(at: dest, resultingItemURL: nil)) != nil {
                    result.freed += file.size
                } else {
                    result.failures.append(L("%@: s'ha mogut a %@", file.displayPath, dest.path))
                }
            } else {
                result.failures.append("\(file.displayPath): \(output.combined.isEmpty ? L("no s'ha pogut moure") : output.combined)")
            }
        }
    }

    // MARK: - Apps del sistema

    /// Apps de /System/Applications: només per mostrar-les. Són al volum del sistema, segellat i de només lectura.
    static func listSystemApps() -> [AppEntry] {
        var urls: [URL] = []
        for root in ["/System/Applications", "/System/Applications/Utilities"] {
            urls += ((try? fm.contentsOfDirectory(at: URL(fileURLWithPath: root), includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "app" }
        }
        return urls.compactMap { url in
            guard let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) as? [String: Any] else { return nil }
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            return AppEntry(url: url, name: name, bundleID: info["CFBundleIdentifier"] as? String ?? "",
                            version: info["CFBundleShortVersionString"] as? String)
        }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - Desinstal·lar

    /// L'app només es pot treure si és un .app dins de /Applications o ~/Applications i no és d'Apple.
    /// Apps d'Apple que formen part del sistema i no es poden (ni s'han de) treure.
    private static let protectedAppleApps: Set<String> = ["com.apple.safari", "com.apple.systempreferences", "com.apple.finder"]

    static func isRemovableApp(_ app: AppEntry) -> Bool {
        let path = app.url.standardizedFileURL.path
        guard path.hasSuffix(".app"), !path.contains("/../"), !path.hasPrefix("/System/"), !PhotoGuard.isProtected(app.url) else { return false }
        if app.isApple {
            // Només apps d'Apple instal·lades a part (App Store) dins /Applications i en un volum on es pot escriure.
            guard path.hasPrefix("/Applications/"), !protectedAppleApps.contains(app.bundleID.lowercased()) else { return false }
            let readOnly = (try? app.url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly ?? true
            return !readOnly
        }
        if path.hasPrefix("/Applications/") { return true }
        if path.hasPrefix(home + "/") && !path.hasPrefix(home + "/Library/Mobile Documents/") { return true }
        return path.hasPrefix("/Library/Application Support/")
    }

    /// Mou els fitxers relacionats a la paperera i després l'app. Si l'app necessita permisos d'administrador,
    /// `appNeedsFinder` queda a cert perquè el model ho demani al Finder (que mostra la contrasenya).
    static func trash(app: AppEntry, files: [RelatedFile]) -> (UninstallResult, appNeedsFinder: Bool) {
        var result = UninstallResult()
        trashWithAdmin(files.filter(\.needsAdmin), into: &result)
        // Els agents de l'usuari es treuen de launchd abans de moure'n el fitxer.
        for file in files where !file.needsAdmin {
            if let job = AppServices.job(at: file.url), job.kind == .userAgent, AppServices.isLoaded(job.target) {
                _ = Shell.run("/bin/launchctl", ["bootout", job.target])
            }
        }
        for file in files where !file.needsAdmin {
            let allowed = file.review ? UserFiles.canTrash(file.url) : Trasher.isSafe(file.url)
            if allowed, let reason = PhotoGuard.check(file.url) {
                result.failures.append(L("%@: no es toca perquè %@", file.displayPath, reason))
                continue
            }
            guard allowed else {
                result.failures.append(L("%@: ubicació protegida", file.displayPath)); continue
            }
            do {
                try fm.trashItem(at: file.url, resultingItemURL: nil)
                result.freed += file.size
            } catch {
                result.failures.append("\(file.displayPath): \(error.localizedDescription)")
            }
        }
        guard isRemovableApp(app) else {
            result.failures.append(L("%@: ubicació protegida", app.name))
            return (result, false)
        }
        do {
            try fm.trashItem(at: app.url, resultingItemURL: nil)
            result.appRemoved = true
            result.freed += app.size
            return (result, false)
        } catch {
            return (result, true)
        }
    }

    @MainActor
    static func trashWithFinder(_ app: AppEntry) -> Bool {
        guard isRemovableApp(app) else { return false }
        let path = app.url.path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var error: NSDictionary?
        NSAppleScript(source: "tell application \"Finder\" to delete (POSIX file \"\(path)\" as alias)")?.executeAndReturnError(&error)
        return error == nil && !FileManager.default.fileExists(atPath: app.url.path)
    }
}

@MainActor
final class UninstallerModel: ObservableObject {
    @Published private(set) var apps: [AppEntry] = []
    @Published private(set) var systemApps: [AppEntry] = []
    @Published private(set) var isLoading = false
    @Published var search = ""
    @Published var selectedID: URL? {
        didSet { if oldValue != selectedID { loadRelated() } }
    }
    @Published private(set) var related: [RelatedFile] = []
    @Published var relatedSelection = Set<URL>()
    @Published private(set) var isLoadingRelated = false
    @Published private(set) var isWorking = false
    @Published var message: String?
    @Published private(set) var runningIDs = Set<String>()
    @Published private(set) var runningURLs = Set<URL>()
    /// App que s'està tancant ara mateix (el botó mostra «Tancant…»).
    @Published private(set) var quittingURL: URL?
    /// App que no s'ha tancat sola: s'ofereix forçar-ne la sortida.
    @Published private(set) var quitFailedURL: URL?
    /// Text del botó mentre es tanca l'app.
    @Published private(set) var quitStatus: String?
    /// Serveis del sistema que tornen a obrir l'app i que només es poden aturar amb la contrasenya.
    @Published private(set) var adminServices: (url: URL, result: ServiceStopResult)?
    private var terminateObserver: NSObjectProtocol?

    var selectedApp: AppEntry? { apps.first { $0.url == selectedID } ?? systemApps.first { $0.url == selectedID } }

    private func matches(_ app: AppEntry) -> Bool {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || app.name.localizedCaseInsensitiveContains(q) || app.bundleID.localizedCaseInsensitiveContains(q)
    }

    var filteredApps: [AppEntry] { apps.filter { !$0.isApple && matches($0) } }
    var filteredAppleApps: [AppEntry] { apps.filter { $0.isApple && matches($0) } }
    var filteredSystemApps: [AppEntry] { systemApps.filter(matches) }

    func isSystemApp(_ app: AppEntry) -> Bool { app.url.path.hasPrefix("/System/") }

    func load() {
        guard !isLoading else { return }
        isLoading = true
        refreshRunning()
        Task {
            let (list, system) = await background(.userInitiated) { (AppUninstaller.listApps(), AppUninstaller.listSystemApps()) }
            apps = list
            systemApps = system
            isLoading = false
            if let id = selectedID, !list.contains(where: { $0.url == id }), !system.contains(where: { $0.url == id }) { selectedID = nil }
        }
    }

    func refreshRunning() {
        let running = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        runningIDs = Set(running.compactMap { $0.bundleIdentifier?.lowercased() })
        runningURLs = Set(running.compactMap { $0.bundleURL?.standardizedFileURL })
        if terminateObserver == nil {
            terminateObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshRunning() }
            }
        }
    }

    func isRunning(_ app: AppEntry) -> Bool {
        (!app.bundleID.isEmpty && runningIDs.contains(app.bundleID.lowercased())) || runningURLs.contains(app.url.standardizedFileURL)
    }

    /// Instàncies obertes de l'app: per identificador o pel camí del paquet (algunes apps no coincideixen en un dels dos).
    private func instances(of app: AppEntry) -> [NSRunningApplication] {
        let url = app.url.standardizedFileURL
        return NSWorkspace.shared.runningApplications.filter { running in
            guard !running.isTerminated, running.processIdentifier != getpid() else { return false }
            if let id = running.bundleIdentifier, !app.bundleID.isEmpty, id.caseInsensitiveCompare(app.bundleID) == .orderedSame { return true }
            return running.bundleURL?.standardizedFileURL == url
        }
    }

    private func loadRelated() {
        related = []
        relatedSelection = []
        isLoadingRelated = false
        guard let app = selectedApp, !isSystemApp(app) else { return }
        isLoadingRelated = true
        let all = apps
        Task {
            let files = await background(.userInitiated) { AppUninstaller.relatedFiles(for: app, allApps: all) }
            guard selectedID == app.url else { return }
            related = files
            relatedSelection = Set(files.filter { !$0.review }.map(\.url))
            isLoadingRelated = false
        }
    }

    func toggle(_ file: RelatedFile) {
        if relatedSelection.contains(file.url) { relatedSelection.remove(file.url) } else { relatedSelection.insert(file.url) }
    }

    var selectedRelatedSize: Int64 { related.filter { relatedSelection.contains($0.url) }.reduce(0) { $0 + $1.size } }

    /// Demana a l'app que es tanqui (com Sortir del menú). Abans, treu de launchd els serveis de l'usuari que
    /// la tornen a obrir (molts programes s'instal·len amb KeepAlive). Si no es tanca en uns segons, la porta al
    /// davant (sovint és que mostra un diàleg, p. ex. «Vols desar els canvis?»). Si encara és oberta o torna a
    /// obrir-se, s'ofereix aturar els serveis del sistema (amb contrasenya) o forçar-ne la sortida, sempre amb confirmació.
    func quit(_ app: AppEntry) {
        guard quittingURL == nil else { return }
        quitFailedURL = nil
        adminServices = nil
        quittingURL = app.url
        quitStatus = L("Tancant…")
        Task {
            let hasServices = await background(.userInitiated) { !AppServices.jobs(for: app).isEmpty }
            if hasServices { quitStatus = L("Aturant els serveis de %@ que la tornen a obrir…", app.name) }
            let stop = await background(.userInitiated) { AppServices.stopUserServices(of: app) }
            quitStatus = L("Tancant…")
            let targets = instances(of: app)
            targets.forEach { _ = $0.terminate() }
            await background(.userInitiated) { AppServices.terminateUserProcesses(of: app) }
            var activated = false
            for step in 1...16 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                let left = targets.filter { !$0.isTerminated }
                if left.isEmpty { break }
                if step == 3 && !activated {
                    activated = true
                    left.first?.activate(options: [.activateIgnoringOtherApps])
                }
            }
            // Es comprova que no torna a obrir-se tota sola.
            if targets.allSatisfy(\.isTerminated) {
                quitStatus = L("Comprovant que no es torna a obrir…")
                try? await Task.sleep(nanoseconds: 2_500_000_000)
            }
            refreshRunning()
            quittingURL = nil
            quitStatus = nil
            if !instances(of: app).isEmpty {
                if !stop.needAdmin.isEmpty || !stop.rootProcesses.isEmpty {
                    adminServices = (app.url, stop)
                } else {
                    quitFailedURL = app.url
                }
            } else {
                message = nil
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    /// Atura amb la contrasenya d'administrador els serveis del sistema i els processos de root de l'app,
    /// i torna a demanar-li que es tanqui.
    func stopAdminServices(_ app: AppEntry) {
        guard let pending = adminServices, pending.url == app.url, quittingURL == nil else { return }
        adminServices = nil
        quittingURL = app.url
        quitStatus = L("Aturant els serveis de %@ que la tornen a obrir…", app.name)
        Task {
            let output = await background(.userInitiated) { () -> Shell.Output in
                let processes = AppServices.processes(of: app).filter { !$0.isMine }
                return Shell.runAsAdmin(AppServices.adminStopCommand(jobs: pending.result.needAdmin, processes: processes))
            }
            quittingURL = nil
            quitStatus = nil
            if output.status != 0 {
                message = L("No s'han pogut aturar els serveis: %@", output.combined)
                adminServices = pending
                return
            }
            if instances(of: app).isEmpty { refreshRunning() } else { quit(app) }
        }
    }

    func forceQuit(_ app: AppEntry) {
        instances(of: app).forEach { _ = $0.forceTerminate() }
        quitFailedURL = nil
        Task {
            try? await Task.sleep(nanoseconds: 800_000_000)
            refreshRunning()
        }
    }

    func uninstall(_ app: AppEntry) {
        guard !isWorking else { return }
        let files = related.filter { relatedSelection.contains($0.url) }
        isWorking = true
        Task {
            let (firstResult, needsFinder) = await background { AppUninstaller.trash(app: app, files: files) }
            var result = firstResult
            if needsFinder {
                if AppUninstaller.trashWithFinder(app) {
                    result.appRemoved = true
                    result.freed += app.size
                } else {
                    result.failures.append(L("%@: no s'ha pogut moure a la paperera", app.name))
                }
            }
            if result.appRemoved {
                withAnimation { apps.removeAll { $0.url == app.url } }
                selectedID = nil
                message = L("%@ s'ha mogut a la paperera (%@).", app.name, result.freed.formattedBytes)
                    + (result.failures.isEmpty ? "" : " " + P("%ld element no s'ha pogut moure.", "%ld elements no s'han pogut moure.", result.failures.count))
            } else {
                message = L("No s'ha pogut desinstal·lar %@.", app.name) + " " + result.failures.joined(separator: " · ")
            }
            isWorking = false
        }
    }
}
