import SwiftUI
import AppKit

enum MaintenanceAction: String, CaseIterable, Identifiable, Sendable {
    case flushDNS, purgeMemory, simulators, homebrew, launchServices, spotlight, restartDock

    var id: String { rawValue }

    var title: String {
        switch self {
        case .flushDNS: return L("Buida la memòria cau de DNS")
        case .purgeMemory: return L("Allibera memòria inactiva")
        case .simulators: return L("Esborra simuladors no disponibles")
        case .homebrew: return L("Neteja Homebrew")
        case .launchServices: return L("Reconstrueix la base de dades d'apps")
        case .spotlight: return L("Reactiva Spotlight")
        case .restartDock: return L("Reinicia el Dock i el Finder")
        }
    }

    var explanation: String {
        switch self {
        case .flushDNS: return L("Útil si algunes webs no carreguen o apunten a una adreça antiga després de canviar de xarxa.")
        case .purgeMemory: return L("Buida la memòria de fitxers en cau. macOS ja ho fa sol; només té sentit si el Mac va lent just després de tancar apps molt grosses.")
        case .simulators: return L("Esborra els dispositius del simulador d'iOS que fan servir versions d'iOS que ja no tens instal·lades.")
        case .homebrew: return L("Esborra versions antigues i baixades de Homebrew i les dependències que ja no fa servir cap programa.")
        case .launchServices: return L("Arregla el menú «Obre amb» amb apps repetides o que ja no hi són. Es tornarà a crear en uns minuts.")
        case .spotlight: return L("Spotlight està desactivat en aquest Mac: per això el Finder i altres apps no troben res amb la cerca.")
        case .restartDock: return L("Si el Dock, el Launchpad o el Finder es queden penjats o mostren icones velles.")
        }
    }

    var symbol: String {
        switch self {
        case .flushDNS: return "network"
        case .purgeMemory: return "memorychip"
        case .simulators: return "iphone.slash"
        case .homebrew: return "mug.fill"
        case .launchServices: return "square.stack.3d.up.fill"
        case .spotlight: return "magnifyingglass"
        case .restartDock: return "dock.rectangle"
        }
    }

    var tint: Color {
        switch self {
        case .flushDNS: return .blue
        case .purgeMemory: return .purple
        case .simulators: return .teal
        case .homebrew: return .orange
        case .launchServices: return .indigo
        case .spotlight: return .gray
        case .restartDock: return .pink
        }
    }

    var needsAdmin: Bool { [.flushDNS, .purgeMemory, .spotlight].contains(self) }

    var confirmation: String {
        switch self {
        case .flushDNS: return L("S'executarà «dscacheutil -flushcache» i «killall -HUP mDNSResponder». Et demanarà la contrasenya d'administrador.")
        case .purgeMemory: return L("S'executarà «purge». El Mac pot anar una mica més lent uns segons. Et demanarà la contrasenya d'administrador.")
        case .simulators: return L("S'executarà «xcrun simctl delete unavailable». Els dispositius esborrats no es poden recuperar, però es poden tornar a crear a Xcode.")
        case .homebrew: return L("S'executaran «brew cleanup» i «brew autoremove». Les versions antigues esborrades no es poden recuperar, però es poden tornar a instal·lar.")
        case .launchServices: return L("S'executarà «lsregister -kill -r» per a tots els dominis. Durant uns minuts, «Obre amb» pot sortir incomplet.")
        case .spotlight: return L("S'executarà «mdutil -i on /System/Volumes/Data». Spotlight indexarà el disc durant una estona i el Mac pot anar més carregat. Et demanarà la contrasenya d'administrador.")
        case .restartDock: return L("Es reiniciaran el Dock i el Finder. Les finestres del Finder es tornaran a obrir.")
        }
    }

    static let xcodeDeveloper = "/Applications/Xcode.app/Contents/Developer"
    static let brew = FileManager.default.fileExists(atPath: "/opt/homebrew/bin/brew") ? "/opt/homebrew/bin/brew" : "/usr/local/bin/brew"
    static let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

    var isAvailable: Bool {
        switch self {
        case .simulators: return FileManager.default.fileExists(atPath: Self.xcodeDeveloper)
        case .homebrew: return FileManager.default.isExecutableFile(atPath: Self.brew)
        default: return true
        }
    }

    private var brewEnv: [String: String] {
        ["PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin", "HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_ENV_HINTS": "1"]
    }

    /// Informació prèvia (només lectura) per mostrar a la targeta.
    func preview() -> String? {
        switch self {
        case .homebrew:
            guard isAvailable else { return nil }
            let out = Shell.run(Self.brew, ["cleanup", "-n"], environment: brewEnv).combined
            if let line = out.split(separator: "\n").last(where: { $0.contains("would free") }) {
                return L("Es podrien alliberar %@", line.components(separatedBy: "approximately ").last?
                    .replacingOccurrences(of: " of disk space.", with: "") ?? String(line))
            }
            return L("No hi ha res per netejar.")
        case .spotlight:
            let out = Shell.run("/usr/bin/mdutil", ["-s", "/System/Volumes/Data"]).combined
            return out.contains("disabled") ? L("Estat: desactivat") : (out.contains("enabled") ? L("Estat: activat") : nil)
        case .simulators:
            guard isAvailable else { return nil }
            let out = Shell.run("/usr/bin/xcrun", ["simctl", "list", "devices", "unavailable"], environment: ["DEVELOPER_DIR": Self.xcodeDeveloper]).stdout
            let count = out.split(separator: "\n").filter { $0.contains("(unavailable") }.count
            return count == 0 ? L("No n'hi ha cap.") : P("%ld dispositiu no disponible.", "%ld dispositius no disponibles.", count)
        default:
            return nil
        }
    }

    func run() -> Shell.Output {
        switch self {
        case .flushDNS:
            return Shell.runAsAdmin("/usr/bin/dscacheutil -flushcache; /usr/bin/killall -HUP mDNSResponder")
        case .purgeMemory:
            return Shell.runAsAdmin("/usr/sbin/purge")
        case .simulators:
            return Shell.run("/usr/bin/xcrun", ["simctl", "delete", "unavailable"], environment: ["DEVELOPER_DIR": Self.xcodeDeveloper])
        case .homebrew:
            var a = Shell.run(Self.brew, ["cleanup"], environment: brewEnv)
            let b = Shell.run(Self.brew, ["autoremove"], environment: brewEnv)
            a.stdout += "\n" + b.stdout
            a.stderr += "\n" + b.stderr
            a.status = a.status == 0 ? b.status : a.status
            return a
        case .launchServices:
            return Shell.run(Self.lsregister, ["-kill", "-r", "-domain", "local", "-domain", "system", "-domain", "user"])
        case .spotlight:
            return Shell.runAsAdmin("/usr/bin/mdutil -i on /System/Volumes/Data")
        case .restartDock:
            return Shell.run("/usr/bin/killall", ["Dock", "Finder"])
        }
    }
}

@MainActor
final class MaintenanceModel: ObservableObject {
    @Published private(set) var running = Set<MaintenanceAction>()
    @Published private(set) var results: [MaintenanceAction: (ok: Bool, text: String)] = [:]
    @Published private(set) var previews: [MaintenanceAction: String] = [:]
    private var loadedPreviews = false

    func loadPreviews() {
        guard !loadedPreviews else { return }
        loadedPreviews = true
        for action in MaintenanceAction.allCases {
            Task {
                if let text = await background(.utility, { action.preview() }) {
                    previews[action] = text
                }
            }
        }
    }

    func run(_ action: MaintenanceAction) {
        guard !running.contains(action), action.isAvailable else { return }
        running.insert(action)
        results[action] = nil
        Task {
            let output = await background(.userInitiated) { action.run() }
            let text = output.combined
            let tail = text.split(separator: "\n").suffix(6).joined(separator: "\n")
            results[action] = (output.ok, output.ok ? (tail.isEmpty ? L("Fet.") : L("Fet.") + "\n" + tail) : (tail.isEmpty ? L("No s'ha pogut fer.") : tail))
            running.remove(action)
            if let text = await background(.utility, { action.preview() }) {
                previews[action] = text
            }
        }
    }
}
