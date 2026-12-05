import Foundation
import Darwin

/// Un servei de launchd (agent o dimoni) que pertany a una app. Molts programes (p. ex. CCleaner)
/// s'instal·len com a agent amb KeepAlive: quan es tanquen, launchd els torna a obrir de seguida.
struct LaunchJob: Hashable, Sendable {
    enum Kind: Sendable {
        /// ~/Library/LaunchAgents: de l'usuari.
        case userAgent
        /// /Library/LaunchAgents: s'executa a la sessió de l'usuari, però el fitxer és del sistema.
        case sharedAgent
        /// /Library/LaunchDaemons: s'executa com a root.
        case daemon
    }
    let label: String
    let plist: URL?
    let kind: Kind
    let keepAlive: Bool

    var target: String { kind == .daemon ? "system/\(label)" : "gui/\(getuid())/\(label)" }
}

/// Processos que corren des de dins del paquet de l'app (l'app, ajudants, serveis XPC…).
struct AppProcess: Hashable, Sendable {
    let pid: pid_t
    let path: String
    /// Propietari del procés; `nil` si no es pot saber (sovint és de root).
    let uid: uid_t?
    var isMine: Bool { uid == getuid() }
}

/// Resultat d'aturar els serveis d'una app.
struct ServiceStopResult: Sendable {
    var stopped: [String] = []
    /// Serveis i processos que només es poden aturar amb la contrasenya d'administrador.
    var needAdmin: [LaunchJob] = []
    var rootProcesses: [AppProcess] = []
    var isEmpty: Bool { stopped.isEmpty && needAdmin.isEmpty && rootProcesses.isEmpty }
}

enum AppServices {
    private static let fm = FileManager.default

    static let launchFolders: [(path: String, kind: LaunchJob.Kind)] = [
        (NSHomeDirectory() + "/Library/LaunchAgents", .userAgent),
        ("/Library/LaunchAgents", .sharedAgent),
        ("/Library/LaunchDaemons", .daemon)
    ]
    static let helperToolsFolder = "/Library/PrivilegedHelperTools"

    private static func bundlePath(_ app: AppEntry) -> String {
        app.url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    private static func isInside(_ path: String, _ bundle: String) -> Bool {
        let p = URL(fileURLWithPath: path).standardizedFileURL.path
        return p.hasPrefix(bundle + "/")
    }

    private static func labelMatches(_ label: String, _ app: AppEntry) -> Bool {
        let id = app.bundleID.lowercased()
        guard !id.isEmpty, !app.isApple else { return false }
        let l = label.lowercased()
        return l == id || l.hasPrefix(id + ".")
    }

    // MARK: - Fitxers de launchd

    /// Agents i dimonis de l'app: el programa és dins del paquet, el fitxer és un enllaç cap a dins del paquet
    /// o l'etiqueta porta l'identificador de l'app. Mai res d'Apple.
    static func jobs(for app: AppEntry) -> [LaunchJob] {
        guard !app.isApple else { return [] }
        let bundle = bundlePath(app)
        var result: [LaunchJob] = []
        for folder in launchFolders {
            let base = URL(fileURLWithPath: folder.path, isDirectory: true)
            for url in (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? [] {
                let file = url.lastPathComponent
                guard file.hasSuffix(".plist"), !file.hasPrefix("."), !Identity.isApple(file) else { continue }
                let dict = NSDictionary(contentsOf: url) as? [String: Any] ?? [:]
                let label = dict["Label"] as? String ?? String(file.dropLast(6))
                guard !Identity.isApple(label) else { continue }
                var match = labelMatches(label, app)
                if !match, let program = LaunchAgentInfo.program(dict) { match = isInside(program, bundle) }
                if !match, let dest = try? fm.destinationOfSymbolicLink(atPath: url.path) {
                    let absolute = dest.hasPrefix("/") ? dest : (folder.path as NSString).appendingPathComponent(dest)
                    match = isInside(absolute, bundle)
                }
                guard match else { continue }
                let keepAlive: Bool
                if let flag = dict["KeepAlive"] as? Bool { keepAlive = flag } else { keepAlive = dict["KeepAlive"] is [String: Any] }
                result.append(LaunchJob(label: label, plist: url, kind: folder.kind, keepAlive: keepAlive))
            }
        }
        return result
    }

    /// Ajudants privilegiats (/Library/PrivilegedHelperTools) de l'app: es diuen com un dels seus dimonis
    /// o porten l'identificador de l'app.
    static func helperTools(for app: AppEntry, jobs: [LaunchJob]) -> [URL] {
        guard !app.isApple else { return [] }
        let labels = Set(jobs.map { $0.label.lowercased() })
        let base = URL(fileURLWithPath: helperToolsFolder, isDirectory: true)
        return ((try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil)) ?? []).filter { url in
            let name = url.lastPathComponent
            guard !name.hasPrefix("."), !Identity.isApple(name) else { return false }
            return labels.contains(name.lowercased()) || labelMatches(name, app)
        }
    }

    /// Cert si el camí és un fitxer de launchd o un ajudant privilegiat que es pot treure amb permís d'administrador.
    static func isAdminServiceFile(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        guard !path.contains("/../") else { return false }
        let parent = url.deletingLastPathComponent().standardizedFileURL.path
        let name = url.lastPathComponent
        guard !name.hasPrefix("."), !Identity.isApple(name) else { return false }
        if parent == helperToolsFolder { return true }
        return (parent == "/Library/LaunchAgents" || parent == "/Library/LaunchDaemons") && name.hasSuffix(".plist")
    }

    /// Etiqueta i tipus del servei d'un fitxer de launchd.
    static func job(at url: URL) -> LaunchJob? {
        let parent = url.deletingLastPathComponent().standardizedFileURL.path
        guard let folder = launchFolders.first(where: { $0.path == parent }), url.lastPathComponent.hasSuffix(".plist") else { return nil }
        let dict = NSDictionary(contentsOf: url) as? [String: Any] ?? [:]
        let label = dict["Label"] as? String ?? String(url.lastPathComponent.dropLast(6))
        guard !Identity.isApple(label) else { return nil }
        return LaunchJob(label: label, plist: url, kind: folder.kind, keepAlive: dict["KeepAlive"] as? Bool ?? false)
    }

    // MARK: - Processos i serveis carregats

    /// Tots els processos que s'executen des de dins del paquet de l'app.
    static func processes(of app: AppEntry) -> [AppProcess] {
        let bundle = bundlePath(app)
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        guard capacity > 64 else { return [] }
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.size)))
        var buffer = [CChar](repeating: 0, count: 4096)
        var result: [AppProcess] = []
        for pid in pids.prefix(max(0, min(count, capacity))) where pid > 0 && pid != getpid() {
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { continue }
            let path = String(cString: buffer)
            guard isInside(path, bundle) else { continue }
            var info = proc_bsdinfo()
            let size = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
            result.append(AppProcess(pid: pid, path: path, uid: size > 0 ? info.pbi_uid : nil))
        }
        return result
    }

    /// Etiquetes dels serveis de la sessió de l'usuari que gestionen aquests processos (`launchctl list`).
    static func userLabels(managing pids: Set<pid_t>) -> [String] {
        guard !pids.isEmpty else { return [] }
        let output = Shell.run("/bin/launchctl", ["list"]).stdout
        return output.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t")
            guard parts.count == 3, let pid = pid_t(parts[0]), pids.contains(pid) else { return nil }
            let label = String(parts[2])
            return Identity.isApple(label) ? nil : label
        }
    }

    static func isLoaded(_ target: String) -> Bool {
        Shell.run("/bin/launchctl", ["print", target]).status == 0
    }

    // MARK: - Aturar

    /// Atura els serveis de l'usuari que tornen a obrir l'app (`launchctl bootout gui/UID/…`, sense contrasenya)
    /// i diu quins serveis del sistema i processos de root queden, que necessiten la contrasenya.
    /// No esborra cap fitxer: en tornar a iniciar la sessió, els serveis tornen a carregar-se.
    static func stopUserServices(of app: AppEntry) -> ServiceStopResult {
        var result = ServiceStopResult()
        let jobs = jobs(for: app)
        let procs = processes(of: app)
        var userTargets: [(label: String, job: LaunchJob)] = []
        for job in jobs where job.kind != .daemon && job.keepAlive && isLoaded(job.target) {
            userTargets.append((job.label, job))
        }
        for label in userLabels(managing: Set(procs.map(\.pid))) where !userTargets.contains(where: { $0.label == label }) {
            userTargets.append((label, LaunchJob(label: label, plist: nil, kind: .userAgent, keepAlive: true)))
        }
        for (label, job) in userTargets {
            let output = Shell.run("/bin/launchctl", ["bootout", job.target])
            if output.status == 0 || !isLoaded(job.target) {
                result.stopped.append(label)
            } else {
                result.needAdmin.append(job)
            }
        }
        for job in jobs where job.kind == .daemon && job.keepAlive && isLoaded(job.target) {
            result.needAdmin.append(job)
        }
        result.rootProcesses = processes(of: app).filter { !$0.isMine }
        return result
    }

    /// Envia SIGTERM als processos de l'usuari que corren des de dins de l'app (ajudants sense finestra).
    static func terminateUserProcesses(of app: AppEntry) {
        for process in processes(of: app) where process.isMine {
            kill(process.pid, SIGTERM)
        }
    }

    /// Ordre (per executar com a root) que treu de launchd els serveis indicats i atura els processos de l'app.
    static func adminStopCommand(jobs: [LaunchJob], processes: [AppProcess]) -> String {
        var commands = jobs.map { "/bin/launchctl bootout \(Shell.quote($0.target)) 2>/dev/null" }
        // Abans de matar, es comprova que el número de procés encara és el mateix programa.
        for process in processes {
            commands.append("[ \"$(/bin/ps -p \(process.pid) -o comm=)\" = \(Shell.quote(process.path)) ] && /bin/kill -TERM \(process.pid)")
        }
        commands.append("true")
        return commands.joined(separator: "; ")
    }
}
