import SwiftUI
import AppKit

@MainActor
final class CleanerModel: ObservableObject {
    enum Phase { case idle, scanning, done }
    enum SelectMode { case safe, all, none }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var status = ""
    @Published private(set) var items: [CleanItem] = [] {
        didSet { rebuildIndex() }
    }
    @Published var selection = Set<URL>() {
        didSet { recomputeSelection() }
    }

    // Índexs precalculats: les vistes no recorren mai la llista sencera en cada redibuixat.
    private var groupsByCategory: [CleanCategory: [ItemGroup]] = [:]
    private var itemsByCategory: [CleanCategory: [CleanItem]] = [:]
    private var totals: [CleanCategory: Int64] = [:]
    private var selectedSizes: [CleanCategory: Int64] = [:]
    private var selectedCounts: [CleanCategory: Int] = [:]
    private(set) var totalSize: Int64 = 0

    private func rebuildIndex() {
        itemsByCategory = Dictionary(grouping: items, by: \.category)
        totals = itemsByCategory.mapValues { $0.reduce(0) { $0 + $1.size } }
        totalSize = totals.values.reduce(0, +)
        groupsByCategory = itemsByCategory.mapValues { list in
            Dictionary(grouping: list, by: \.groupKey)
                .map { key, value in ItemGroup(id: key, name: value[0].groupName, items: value.sorted { $0.size > $1.size }) }
                .sorted { $0.size == $1.size ? $0.name < $1.name : $0.size > $1.size }
        }
        recomputeSelection()
    }

    private func recomputeSelection() {
        var sizes: [CleanCategory: Int64] = [:]
        var counts: [CleanCategory: Int] = [:]
        for item in items where selection.contains(item.url) {
            sizes[item.category, default: 0] += item.size
            counts[item.category, default: 0] += 1
        }
        selectedSizes = sizes
        selectedCounts = counts
    }
    @Published private(set) var disk = DiskInfo.current()
    @Published private(set) var trashSize: Int64?
    @Published private(set) var hasFullDiskAccess = Permissions.hasFullDiskAccess()
    @Published var lastResult: CleanResult?
    @Published private(set) var isWorking = false
    @Published var trashNotice: String?
    @Published private(set) var downloadsScanned = false
    @Published private(set) var isScanningDownloads = false

    /// Revisa ~/Downloads (instal·ladors). Va a part perquè macOS hi demana permís la primera vegada.
    func scanDownloads() {
        guard !isScanningDownloads else { return }
        isScanningDownloads = true
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        Task {
            let found = await background { Scanner(apps: InstalledApps.discover(running: running)).scanDownloads() }
            items.removeAll { $0.category == .installers }
            items += found
            selection.formUnion(found.filter { $0.confidence == .safe && !$0.inUse }.map(\.url))
            downloadsScanned = true
            isScanningDownloads = false
        }
    }

    // MARK: - Accions

    func scan() {
        guard phase != .scanning, !isWorking else { return }
        phase = .scanning
        status = L("Fent inventari de les apps instal·lades…")
        lastResult = nil
        hasFullDiskAccess = Permissions.hasFullDiskAccess()
        let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        let report: @Sendable (String) -> Void = { [weak self] message in
            Task { @MainActor in self?.status = message }
        }
        Task {
            let found = await background(.userInitiated) { () -> [CleanItem] in
                let apps = InstalledApps.discover(running: running)
                let scanner = Scanner(apps: apps)
                scanner.progress = report
                return scanner.scanAll()
            }
            let trash = await background { Trasher.trashSize() }
            items = found
            selection = Set(found.filter { $0.confidence == .safe && !$0.inUse }.map(\.url))
            if downloadsScanned { downloadsScanned = false; scanDownloads() }
            trashSize = trash
            disk = DiskInfo.current()
            withAnimation(.easeInOut(duration: 0.35)) { phase = .done }
        }
    }

    func trashSelected(in category: CleanCategory) {
        let targets = selectedItems(in: category)
        guard !targets.isEmpty, !isWorking else { return }
        isWorking = true
        Task {
            let result = await background { Trasher.trash(targets) }
            withAnimation(.easeInOut) {
                items.removeAll { result.trashed.contains($0.url) }
            }
            selection.subtract(result.trashed)
            lastResult = result
            trashSize = await background { Trasher.trashSize() }
            disk = DiskInfo.current()
            isWorking = false
        }
    }

    func emptyTrash() {
        guard !isWorking else { return }
        isWorking = true
        Task {
            let outcome = await background { Trasher.emptyTrashDirectly() }
            switch outcome {
            case .done:
                trashNotice = nil
            case .keptPhotos(let n):
                trashNotice = P("S'ha buidat la paperera, però s'hi ha deixat %ld element amb fotos o vídeos: Neteja no esborra mai fotos.", "S'ha buidat la paperera, però s'hi han deixat %ld elements amb fotos o vídeos: Neteja no esborra mai fotos.", n)
            case .noAccess:
                trashNotice = Trasher.emptyTrashWithFinder()
                    ? nil
                    : L("La paperera conté fotos o vídeos, o no s'ha pogut revisar. Neteja no l'ha buidada: fes-ho tu des del Finder si n'estàs segur.")
            }
            try? await Task.sleep(nanoseconds: 700_000_000)
            let trash = await background { Trasher.trashSize() }
            withAnimation(.easeInOut(duration: 0.35)) { trashSize = trash }
            withAnimation { disk = DiskInfo.current() }
            lastResult = nil
            isWorking = false
        }
    }

    /// Mou a la paperera tot el que està seleccionat, de totes les categories.
    func trashAllSelected() {
        let targets = items.filter { selection.contains($0.url) }
        guard !targets.isEmpty, !isWorking else { return }
        isWorking = true
        Task {
            let result = await background { Trasher.trash(targets) }
            withAnimation(.easeInOut) {
                items.removeAll { result.trashed.contains($0.url) }
            }
            selection.subtract(result.trashed)
            lastResult = result
            let trash = await background { Trasher.trashSize() }
            withAnimation(.easeInOut(duration: 0.35)) { trashSize = trash }
            disk = DiskInfo.current()
            isWorking = false
        }
    }

    func refreshPermissions() {
        hasFullDiskAccess = Permissions.hasFullDiskAccess()
        disk = DiskInfo.current()
    }

    // MARK: - Consultes

    func items(in category: CleanCategory) -> [CleanItem] { itemsByCategory[category] ?? [] }
    func size(of category: CleanCategory) -> Int64 { totals[category] ?? 0 }
    func groups(for category: CleanCategory) -> [ItemGroup] { groupsByCategory[category] ?? [] }

    func selectedItems(in category: CleanCategory) -> [CleanItem] {
        items(in: category).filter { selection.contains($0.url) }
    }

    func selectedSize(in category: CleanCategory) -> Int64 { selectedSizes[category] ?? 0 }
    func selectedCount(in category: CleanCategory) -> Int { selectedCounts[category] ?? 0 }

    var totalSelectedSize: Int64 { selectedSizes.values.reduce(0, +) }
    var totalSelectedCount: Int { selectedCounts.values.reduce(0, +) }

    func state(of category: CleanCategory) -> CheckState {
        let n = selectedCount(in: category)
        if n == 0 { return .off }
        return n == items(in: category).count ? .on : .mixed
    }

    /// Marca o desmarca una categoria sencera. En marcar-la, només s'hi afegeixen els elements segurs
    /// (els «Revisa» s'han de marcar un per un); si ja n'hi havia algun de marcat, es desmarca tot.
    func hasSafeItems(in category: CleanCategory) -> Bool {
        items(in: category).contains { $0.confidence == .safe && !$0.inUse }
    }

    func toggle(_ category: CleanCategory) {
        if state(of: category) == .off {
            select(.safe, in: category)
        } else {
            select(.none, in: category)
        }
    }

    func state(of group: ItemGroup) -> CheckState {
        let n = group.items.filter { selection.contains($0.url) }.count
        if n == 0 { return .off }
        return n == group.items.count ? .on : .mixed
    }

    func toggle(_ group: ItemGroup) {
        var next = selection
        if state(of: group) == .on {
            group.items.forEach { next.remove($0.url) }
        } else {
            group.items.forEach { next.insert($0.url) }
        }
        selection = next
    }

    func toggle(_ item: CleanItem) {
        if selection.contains(item.url) { selection.remove(item.url) } else { selection.insert(item.url) }
    }

    func select(_ mode: SelectMode, in category: CleanCategory) {
        let all = items(in: category)
        var next = selection
        all.forEach { next.remove($0.url) }
        switch mode {
        case .none: break
        case .all: all.forEach { next.insert($0.url) }
        case .safe: all.filter { $0.confidence == .safe && !$0.inUse }.forEach { next.insert($0.url) }
        }
        selection = next
    }
}
