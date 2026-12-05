import SwiftUI
import AppKit
import CryptoKit

// MARK: - Seguretat per a fitxers de l'usuari

enum UserFiles {
    private static var home: String { NSHomeDirectory() }

    /// Carpetes estàndard de la carpeta d'inici que no es poden moure senceres.
    private static let protectedTopLevel: Set<String> = [
        "Applications", "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public", ".Trash"
    ]

    /// Un fitxer o carpeta de l'usuari es pot moure a la paperera si és dins de la carpeta d'inici,
    /// no és una carpeta estàndard sencera, no és dins de la paperera i, si és a ~/Library,
    /// segueix la mateixa regla que la resta de Neteja (mai una carpeta de primer nivell, mai res d'Apple).
    static func canTrash(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(home + "/"), !path.contains("/../") else { return false }
        let parts = path.dropFirst(home.count + 1).split(separator: "/").map(String.init)
        guard let first = parts.first else { return false }
        if first == ".Trash" { return false }
        if PhotoGuard.isProtected(url) { return false }
        if first == "Library" { return Trasher.isSafe(url) }
        if parts.count == 1 && protectedTopLevel.contains(first) { return false }
        return FileManager.default.fileExists(atPath: path)
    }

    static func trash(_ urls: [URL], sizes: [URL: Int64]) -> CleanResult {
        var result = CleanResult()
        for url in urls {
            let shown = url.path.replacingOccurrences(of: home, with: "~")
            guard canTrash(url) else {
                result.failures.append(L("%@: ubicació protegida", shown))
                continue
            }
            if let reason = PhotoGuard.check(url) {
                result.failures.append(L("%@: no es toca perquè %@", shown, reason))
                continue
            }
            do {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                result.trashed.insert(url)
                result.freed += sizes[url] ?? 0
            } catch {
                result.failures.append("\(shown): \(error.localizedDescription)")
            }
        }
        return result
    }
}

// MARK: - Fitxers grans

struct LargeFile: Identifiable, Hashable, Sendable {
    let url: URL
    var id: URL { url }
    let size: Int64
    let lastUsed: Date?
    let modified: Date?
    let isPackage: Bool

    var displayPath: String { url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
    var referenceDate: Date? { lastUsed ?? modified }

    func isOld(months: Int = 6) -> Bool {
        guard let date = referenceDate else { return false }
        return date < Calendar.current.date(byAdding: .month, value: -months, to: Date())!
    }
}

enum LargeFileScanner {
    private static let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey,
                                                 .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                                 .contentAccessDateKey, .contentModificationDateKey]

    /// Recorre la carpeta d'inici (sense ~/Library ni carpetes ocultes). Els paquets (biblioteques de Fotos, apps…)
    /// compten com un sol element.
    static func scan(minimum: Int64, progress: @escaping (String) -> Void) -> [LargeFile] {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let fm = FileManager.default
        var out: [LargeFile] = []
        let roots = ((try? fm.contentsOfDirectory(at: home, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? [])
            .filter { $0.lastPathComponent != "Library" && !PhotoGuard.isProtected($0) }
        for root in roots {
            progress(L("Revisant ~/%@…", root.lastPathComponent))
            let values = try? root.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true { continue }
            if values?.isRegularFile == true || values?.isPackage == true {
                if let file = make(root, values: values, minimum: minimum) { out.append(file) }
                continue
            }
            guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                                 options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                 errorHandler: { _, _ in true }) else { continue }
            for case let url as URL in enumerator {
                if FileSizer.isPrivateLibrary(url) { enumerator.skipDescendants(); continue }
                let v = try? url.resourceValues(forKeys: Set(keys))
                if v?.isSymbolicLink == true { continue }
                if v?.isRegularFile == true || v?.isPackage == true {
                    if let file = make(url, values: v, minimum: minimum) { out.append(file) }
                }
            }
        }
        return out.sorted { $0.size > $1.size }
    }

    private static func make(_ url: URL, values: URLResourceValues?, minimum: Int64) -> LargeFile? {
        if FileSizer.isPrivateLibrary(url) || PhotoGuard.isProtected(url) { return nil }
        let isPackage = values?.isPackage == true && values?.isRegularFile != true
        let size = isPackage ? FileSizer.allocatedSize(of: url) : Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        guard size >= minimum else { return nil }
        return LargeFile(url: url, size: size, lastUsed: values?.contentAccessDate, modified: values?.contentModificationDate,
                         isPackage: isPackage)
    }
}

@MainActor
final class LargeFilesModel: ObservableObject {
    @Published private(set) var files: [LargeFile] = []
    @Published private(set) var isScanning = false
    @Published private(set) var status = ""
    @Published private(set) var scanned = false
    @Published var threshold: Int64 = 100 * 1_000_000
    @Published var onlyOld = false
    @Published var selection = Set<URL>()
    @Published var lastResult: CleanResult?
    @Published private(set) var isWorking = false

    static let thresholds: [(String, Int64)] = [("50 MB", 50_000_000), ("100 MB", 100_000_000), ("500 MB", 500_000_000), ("1 GB", 1_000_000_000)]

    var visible: [LargeFile] {
        files.filter { $0.size >= threshold && (!onlyOld || $0.isOld()) }
    }

    var totalSize: Int64 { files.filter { $0.size >= threshold }.reduce(0) { $0 + $1.size } }
    var selectedFiles: [LargeFile] { visible.filter { selection.contains($0.url) } }
    var selectedSize: Int64 { selectedFiles.reduce(0) { $0 + $1.size } }

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        lastResult = nil
        selection = []
        let report: @Sendable (String) -> Void = { [weak self] text in Task { @MainActor in self?.status = text } }
        Task {
            // Es busca sempre des de 50 MB perquè canviar el llindar no obligui a tornar a buscar.
            files = await background(.userInitiated) { LargeFileScanner.scan(minimum: 50_000_000, progress: report) }
            isScanning = false
            scanned = true
        }
    }

    func toggle(_ file: LargeFile) {
        if selection.contains(file.url) { selection.remove(file.url) } else { selection.insert(file.url) }
    }

    func trashSelected() {
        let targets = selectedFiles
        guard !targets.isEmpty, !isWorking else { return }
        isWorking = true
        let sizes = Dictionary(uniqueKeysWithValues: targets.map { ($0.url, $0.size) })
        Task {
            let result = await background { UserFiles.trash(targets.map(\.url), sizes: sizes) }
            withAnimation { files.removeAll { result.trashed.contains($0.url) } }
            selection.subtract(result.trashed)
            lastResult = result
            isWorking = false
        }
    }
}

// MARK: - Duplicats

struct DuplicateFile: Identifiable, Hashable, Sendable {
    let url: URL
    var id: URL { url }
    let size: Int64
    let created: Date?
    var displayPath: String { url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") }
}

struct DuplicateGroup: Identifiable, Hashable, Sendable {
    let id: String
    /// Ordenats del més antic al més nou: el primer és l'«original».
    let files: [DuplicateFile]
    var size: Int64 { files.first?.size ?? 0 }
    var wasted: Int64 { size * Int64(max(files.count - 1, 0)) }
}

enum DuplicateFinder {
    static let folders = ["Desktop", "Documents", "Downloads", "Movies", "Music"]
    private static let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .creationDateKey,
                                                 .fileResourceIdentifierKey, .isPackageKey]

    static func scan(progress: @escaping (String) -> Void) -> [DuplicateGroup] {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let fm = FileManager.default
        var bySize: [Int64: [DuplicateFile]] = [:]
        var seenInodes = Set<String>()
        for folder in folders {
            progress(L("Llistant ~/%@…", folder))
            let root = home.appendingPathComponent(folder, isDirectory: true)
            guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys,
                                                 options: [.skipsHiddenFiles, .skipsPackageDescendants],
                                                 errorHandler: { _, _ in true }) else { continue }
            for case let url as URL in enumerator {
                if FileSizer.isPrivateLibrary(url) { enumerator.skipDescendants(); continue }
                guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true, v.isSymbolicLink != true,
                      let size = v.fileSize, size >= 1_000_000, !PhotoGuard.isProtected(url) else { continue }
                // Enllaços durs al mateix fitxer no són duplicats.
                if let rid = v.fileResourceIdentifier { if !seenInodes.insert(String(describing: rid)).inserted { continue } }
                bySize[Int64(size), default: []].append(DuplicateFile(url: url, size: Int64(size), created: v.creationDate))
            }
        }
        let candidates = bySize.values.filter { $0.count > 1 }
        var groups: [DuplicateGroup] = []
        var done = 0
        for sameSize in candidates {
            done += 1
            if done % 20 == 0 { progress(L("Comparant fitxers… %ld de %ld", done, candidates.count)) }
            let byHead = Dictionary(grouping: sameSize) { hash($0.url, limit: 65_536) ?? UUID().uuidString }
            for heads in byHead.values where heads.count > 1 {
                let byFull = Dictionary(grouping: heads) { hash($0.url, limit: nil) ?? UUID().uuidString }
                for (digest, files) in byFull where files.count > 1 {
                    let sorted = files.sorted { ($0.created ?? .distantFuture) < ($1.created ?? .distantFuture) }
                    groups.append(DuplicateGroup(id: digest, files: sorted))
                }
            }
        }
        return groups.sorted { $0.wasted > $1.wasted }
    }

    /// SHA-256 llegint per trossos (no carrega el fitxer sencer a memòria).
    static func hash(_ url: URL, limit: Int?) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        var remaining = limit ?? Int.max
        while remaining > 0 {
            let chunk = min(1_048_576, remaining)
            guard let data = try? handle.read(upToCount: chunk), !data.isEmpty else { break }
            hasher.update(data: data)
            remaining -= data.count
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
final class DuplicatesModel: ObservableObject {
    @Published private(set) var groups: [DuplicateGroup] = []
    @Published private(set) var isScanning = false
    @Published private(set) var scanned = false
    @Published private(set) var status = ""
    @Published var selection = Set<URL>()
    @Published var lastResult: CleanResult?
    @Published private(set) var isWorking = false

    var totalWasted: Int64 { groups.reduce(0) { $0 + $1.wasted } }
    var selectedFiles: [DuplicateFile] { groups.flatMap(\.files).filter { selection.contains($0.url) } }
    var selectedSize: Int64 { selectedFiles.reduce(0) { $0 + $1.size } }

    func scan() {
        guard !isScanning else { return }
        isScanning = true
        lastResult = nil
        let report: @Sendable (String) -> Void = { [weak self] text in Task { @MainActor in self?.status = text } }
        Task {
            let found = await background(.userInitiated) { DuplicateFinder.scan(progress: report) }
            groups = found
            // Es preseleccionen totes les còpies menys la més antiga de cada grup.
            selection = Set(found.flatMap { $0.files.dropFirst().map(\.url) })
            isScanning = false
            scanned = true
        }
    }

    func toggle(_ file: DuplicateFile, in group: DuplicateGroup) {
        if selection.contains(file.url) {
            selection.remove(file.url)
        } else {
            // Mai no es pot marcar l'última còpia que queda d'un grup.
            let others = group.files.filter { $0.url != file.url }
            guard others.contains(where: { !selection.contains($0.url) }) else { return }
            selection.insert(file.url)
        }
    }

    func trashSelected() {
        guard !isWorking else { return }
        // Comprovació final: a cada grup n'ha de quedar com a mínim una còpia sense marcar.
        var targets: [URL] = []
        for group in groups {
            let marked = group.files.filter { selection.contains($0.url) }
            guard marked.count < group.files.count else { continue }
            targets += marked.map(\.url)
        }
        guard !targets.isEmpty else { return }
        isWorking = true
        let sizes = Dictionary(uniqueKeysWithValues: groups.flatMap(\.files).map { ($0.url, $0.size) })
        Task {
            let result = await background { UserFiles.trash(targets, sizes: sizes) }
            withAnimation {
                groups = groups.compactMap { group in
                    let remaining = group.files.filter { !result.trashed.contains($0.url) }
                    return remaining.count > 1 ? DuplicateGroup(id: group.id, files: remaining) : nil
                }
            }
            selection.subtract(result.trashed)
            lastResult = result
            isWorking = false
        }
    }
}

// MARK: - Analitzador d'espai

struct SpaceNode: Identifiable, Hashable, Sendable {
    let url: URL
    var id: URL { url }
    var size: Int64
    let isDirectory: Bool
    var done: Bool
    /// Fototeca o biblioteca de Música/TV: no s'hi entra per no demanar permisos.
    var isPrivate = false
    /// Conté fotos o vídeos: només es mostra la mida, mai el botó de la paperera.
    var containsMedia = false
}

@MainActor
final class SpaceAnalyzerModel: ObservableObject {
    @Published private(set) var path: [URL] = [URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)]
    @Published private(set) var children: [SpaceNode] = []
    @Published private(set) var isLoading = false
    @Published private(set) var progress: Double = 0
    @Published var lastResult: CleanResult?
    @Published private(set) var isWorking = false

    private var cache: [URL: [SpaceNode]] = [:]
    private var generation = 0

    var current: URL { path.last! }
    var total: Int64 { children.reduce(0) { $0 + $1.size } }
    var isInsideHome: Bool { current.path.hasPrefix(NSHomeDirectory()) }

    func open(_ url: URL) {
        path.append(url)
        load()
    }

    func goTo(index: Int) {
        guard index < path.count else { return }
        path = Array(path.prefix(index + 1))
        load()
    }

    func startAtHome() {
        path = [URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)]
        load()
    }

    func startAtRoot() {
        path = [URL(fileURLWithPath: "/", isDirectory: true)]
        load()
    }

    func reload() {
        cache[current] = nil
        load()
    }

    func load() {
        let dir = current
        generation += 1
        let gen = generation
        if let cached = cache[dir] {
            children = cached
            isLoading = false
            progress = 1
            return
        }
        isLoading = true
        progress = 0
        let isRoot = dir.path == "/"
        let entries = Self.list(dir, rootOnly: isRoot)
        children = entries
        guard !entries.isEmpty else {
            isLoading = false
            progress = 1
            return
        }
        Task {
            var completed = 0
            await withTaskGroup(of: (Int, (Int64, Bool)).self) { group in
                var next = 0
                while next < min(6, entries.count) {
                    let i = next
                    let url = entries[i].url
                    group.addTask { (i, await background { Self.measure(url) }) }
                    next += 1
                }
                while let (i, measured) = await group.next() {
                    guard gen == generation else { group.cancelAll(); return }
                    children[i].size = measured.0
                    children[i].containsMedia = measured.1
                    children[i].done = true
                    completed += 1
                    progress = Double(completed) / Double(entries.count)
                    if next < entries.count {
                        let j = next
                        let url = entries[j].url
                        group.addTask { (j, await background { Self.measure(url) }) }
                        next += 1
                    }
                }
            }
            guard gen == generation else { return }
            children.sort { $0.size > $1.size }
            cache[dir] = children
            isLoading = false
        }
    }

    nonisolated private static func measure(_ url: URL) -> (Int64, Bool) {
        var media = false
        let size = FileSizer.allocatedSize(of: url, containsMedia: &media)
        return (size, media)
    }

    private static func list(_ dir: URL, rootOnly: Bool) -> [SpaceNode] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .totalFileAllocatedSizeKey]
        let urls = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [])) ?? []
        return urls.compactMap { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            if v?.isSymbolicLink == true { return nil }
            let isDir = v?.isDirectory == true
            if rootOnly {
                // A l'arrel només carpetes que es poden llegir, sense els volums i dispositius especials.
                guard isDir, !["dev", "Volumes", "System", "cores", "private", "tmp", "var", "etc", "bin", "sbin"].contains(url.lastPathComponent),
                      fm.isReadableFile(atPath: url.path) else { return nil }
            }
            let isPrivate = FileSizer.isPrivateLibrary(url)
            return SpaceNode(url: url, size: isDir ? 0 : Int64(v?.totalFileAllocatedSize ?? 0),
                             isDirectory: isDir && v?.isPackage != true && !isPrivate, done: !isDir || isPrivate, isPrivate: isPrivate,
                             containsMedia: isPrivate || PhotoGuard.isProtected(url))
        }
    }

    func canTrash(_ node: SpaceNode) -> Bool {
        node.done && !node.containsMedia && !node.isPrivate && UserFiles.canTrash(node.url)
    }

    func trash(_ node: SpaceNode) {
        guard canTrash(node), !isWorking else { return }
        isWorking = true
        Task {
            let result = await background { UserFiles.trash([node.url], sizes: [node.url: node.size]) }
            lastResult = result
            if !result.trashed.isEmpty {
                withAnimation { children.removeAll { $0.url == node.url } }
                // Les carpetes de sobre ja no tenen la mida bona.
                for url in path { cache[url] = nil }
                cache[current] = children
            }
            isWorking = false
        }
    }
}
