import AppKit

/// Inventari de tot el que està instal·lat: apps, ajudants interns, extensions, panells, plugins i serveis.
final class InstalledApps {
    private(set) var bundleIDs = Set<String>()
    private var prefixes3 = Set<String>()
    private var vendors = Set<String>()
    private var names = Set<String>()
    private var running = Set<String>()
    private var lsCache: [String: Bool] = [:]
    private let fm = FileManager.default

    private static let bundleExtensions: Set<String> = [
        "app", "prefpane", "saver", "qlgenerator", "mdimporter", "plugin", "component", "vst", "vst3", "aaxplugin", "clap",
        "appex", "xpc", "kext", "systemextension", "bundle", "driver", "service"
    ]
    private static let nestedFolders = [
        "Library/LoginItems", "Library/LaunchServices", "Library/SystemExtensions", "Library/QuickLook", "Library/Spotlight",
        "Helpers", "Frameworks", "PlugIns", "XPCServices", "SharedSupport", "Resources", "MacOS"
    ]

    static func discover(running: [String]) -> InstalledApps {
        let apps = InstalledApps()
        running.forEach { apps.add(id: $0); apps.running.insert($0.lowercased()) }
        if let own = Bundle.main.bundleIdentifier { apps.add(id: own) }

        let home = NSHomeDirectory()
        let roots: [(String, Int)] = [
            ("/Applications", 3), ("/System/Applications", 2), ("/System/Library/CoreServices", 1),
            (home + "/Applications", 3),
            ("/Library/PreferencePanes", 1), (home + "/Library/PreferencePanes", 1),
            ("/Library/Screen Savers", 1), (home + "/Library/Screen Savers", 1),
            ("/Library/Input Methods", 1), (home + "/Library/Input Methods", 1),
            ("/Library/Audio/Plug-Ins", 2), (home + "/Library/Audio/Plug-Ins", 2),
            ("/Library/Internet Plug-Ins", 1), ("/Library/QuickLook", 1), (home + "/Library/QuickLook", 1),
            ("/Library/Spotlight", 1), ("/Library/Extensions", 1), ("/Library/SystemExtensions", 3),
            ("/Library/Application Support", 3), (home + "/Library/Application Support", 2),
            ("/opt/homebrew/Caskroom", 3), ("/usr/local/Caskroom", 3)
        ]
        for (path, depth) in roots {
            apps.scan(directory: URL(fileURLWithPath: path, isDirectory: true), depth: depth)
        }

        // Serveis d'inici vàlids (el programa existeix): els seus identificadors també compten com a instal·lats.
        for dir in ["/Library/LaunchAgents", "/Library/LaunchDaemons", home + "/Library/LaunchAgents"] {
            let urls = (try? apps.fm.contentsOfDirectory(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: nil)) ?? []
            for url in urls where url.pathExtension == "plist" {
                guard let dict = NSDictionary(contentsOf: url) as? [String: Any],
                      let label = dict["Label"] as? String,
                      let program = LaunchAgentInfo.program(dict),
                      apps.fm.fileExists(atPath: program) else { continue }
                apps.add(id: label)
            }
        }
        return apps
    }

    // MARK: - Recollida

    private func scan(directory: URL, depth: Int) {
        guard depth >= 0,
              let children = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        else { return }
        for child in children {
            if Self.bundleExtensions.contains(child.pathExtension.lowercased()) {
                register(bundle: child, nestedDepth: 3)
            } else if depth > 0, (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                scan(directory: child, depth: depth - 1)
            }
        }
    }

    private func infoPlist(of bundle: URL) -> [String: Any]? {
        for candidate in ["Contents/Info.plist", "Info.plist", "Resources/Info.plist"] {
            if let dict = NSDictionary(contentsOf: bundle.appendingPathComponent(candidate)) as? [String: Any] { return dict }
        }
        return nil
    }

    private func register(bundle url: URL, nestedDepth: Int) {
        if let info = infoPlist(of: url) {
            if let id = info["CFBundleIdentifier"] as? String { add(id: id) }
            for key in ["CFBundleName", "CFBundleDisplayName", "CFBundleExecutable"] {
                if let n = info[key] as? String { add(name: n) }
            }
        }
        add(name: url.deletingPathExtension().lastPathComponent)

        guard nestedDepth > 0 else { return }
        var folders = Self.nestedFolders.map { url.appendingPathComponent("Contents").appendingPathComponent($0) }
        folders.append(url.appendingPathComponent("Wrapper"))          // apps d'iPhone/iPad a Mac M1
        folders.append(url.appendingPathComponent("WrappedBundle"))
        folders.append(url.appendingPathComponent("Versions/A/Helpers"))
        for folder in folders {
            let children = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            for child in children {
                let ext = child.pathExtension.lowercased()
                if Self.bundleExtensions.contains(ext) || ext == "framework" {
                    register(bundle: child, nestedDepth: nestedDepth - 1)
                }
            }
        }
    }

    private func add(id: String) {
        let l = id.lowercased()
        guard !l.isEmpty else { return }
        bundleIDs.insert(l)
        let parts = l.split(separator: ".")
        if parts.count >= 3 { prefixes3.insert(parts.prefix(3).joined(separator: ".")) }
        if parts.count >= 2 { vendors.insert(parts.prefix(2).joined(separator: ".")) }
    }

    private func add(name: String) {
        let n = Identity.normalize(name)
        if n.count >= 3 { names.insert(n) }
    }

    // MARK: - Consultes (sempre conservadores: en cas de dubte, "està instal·lat")

    func owns(identifier: String) -> Bool {
        let id = identifier.lowercased()
        if bundleIDs.contains(id) { return true }
        let parts = id.split(separator: ".")
        if parts.count >= 3, prefixes3.contains(parts.prefix(3).joined(separator: ".")) { return true }
        if parts.count == 2, vendors.contains(id) { return true }
        for b in bundleIDs where b.hasPrefix(id + ".") || id.hasPrefix(b + ".") { return true }
        if parts.count >= 2, let last = parts.last {
            let n = Identity.normalize(String(last))
            if n.count >= 4, names.contains(n) { return true }
        }
        return launchServicesKnows(identifier)
    }

    func vendorHasApps(identifier: String) -> Bool {
        let parts = identifier.lowercased().split(separator: ".")
        guard parts.count >= 2 else { return false }
        return vendors.contains(parts.prefix(2).joined(separator: "."))
    }

    func isRunning(identifier: String) -> Bool {
        let id = identifier.lowercased()
        return running.contains { $0 == id || $0.hasPrefix(id + ".") || id.hasPrefix($0 + ".") }
    }

    func matches(name: String) -> Bool {
        let n = Identity.normalize(name)
        guard n.count >= 3 else { return true }
        if names.contains(n) { return true }
        for existing in names where existing.count >= 4 {
            if existing.contains(n) || n.contains(existing) { return true }
        }
        for id in bundleIDs {
            for component in id.split(separator: ".") where component.count >= 3 {
                if Identity.normalize(String(component)) == n { return true }
            }
        }
        return false
    }

    private func launchServicesKnows(_ id: String) -> Bool {
        if let cached = lsCache[id] { return cached }
        var known = false
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
           fm.fileExists(atPath: url.path), !url.path.contains("/.Trash/") {
            known = true
        }
        lsCache[id] = known
        return known
    }
}
