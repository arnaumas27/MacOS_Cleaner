import SwiftUI
import AppKit

/// Les quatre seccions de l'app.
enum SidebarItem: String, CaseIterable, Hashable {
    case clean, space, apps, performance

    var title: String {
        switch self {
        case .clean: return L("Neteja")
        case .space: return L("Espai")
        case .apps: return L("Apps")
        case .performance: return L("Rendiment")
        }
    }

    var style: SectionStyle {
        switch self {
        case .clean: return .clean
        case .space: return .space
        case .apps: return .apps
        case .performance: return .performance
        }
    }

    var shortcut: KeyEquivalent {
        switch self {
        case .clean: return "1"
        case .space: return "2"
        case .apps: return "3"
        case .performance: return "4"
        }
    }

    static let storageKey = "section"
}

enum SpaceTab: String, CaseIterable, Identifiable {
    case analyzer, largeFiles, duplicates
    var id: String { rawValue }
    var title: String {
        switch self {
        case .analyzer: return L("Analitzador")
        case .largeFiles: return L("Fitxers grans")
        case .duplicates: return L("Duplicats")
        }
    }
}

enum PerformanceTab: String, CaseIterable, Identifiable {
    case monitor, startup, maintenance
    var id: String { rawValue }
    var title: String {
        switch self {
        case .monitor: return L("Monitor")
        case .startup: return L("Elements d'inici")
        case .maintenance: return L("Manteniment")
        }
    }
}

struct ContentView: View {
    @EnvironmentObject private var model: CleanerModel
    @EnvironmentObject private var startup: StartupItemsModel
    @AppStorage(SidebarItem.storageKey) private var section: SidebarItem = .clean
    @State private var spaceTab: SpaceTab = .analyzer
    @State private var performanceTab: PerformanceTab = .monitor

    init() {}

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<SidebarItem?>(get: { section }, set: { if let new = $0 { section = new } })) {
                ForEach(SidebarItem.allCases, id: \.self) { item in
                    SidebarLabel(title: item.title, style: item.style, trailing: trailing(for: item))
                        .tag(item)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            Group {
                switch section {
                case .clean:
                    CleanView {
                        performanceTab = .startup
                        section = .performance
                    }
                case .space:
                    TabbedSection(selection: $spaceTab) { tab in
                        switch tab {
                        case .analyzer: SpaceAnalyzerView()
                        case .largeFiles: LargeFilesView()
                        case .duplicates: DuplicatesView()
                        }
                    }
                case .apps:
                    UninstallerView()
                case .performance:
                    TabbedSection(selection: $performanceTab) { tab in
                        switch tab {
                        case .monitor: PerformanceView()
                        case .startup: StartupItemsView()
                        case .maintenance: MaintenanceView()
                        }
                    }
                }
            }
            .id(section)
            .navigationTitle(Text(verbatim: "Neteja"))
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.scan()
                } label: {
                    Label("Torna a analitzar", systemImage: "arrow.clockwise")
                }
                .help(L("Torna a analitzar (⌘R)"))
                .disabled(model.phase == .scanning || model.isWorking)
            }
        }
        .task {
            if model.phase == .idle { model.scan() }
            if startup.items.isEmpty { startup.load() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPermissions()
        }
    }

    private func trailing(for item: SidebarItem) -> String? {
        switch item {
        case .clean:
            guard model.phase == .done else { return nil }
            let total = model.totalSize + (model.trashSize ?? 0)
            return total > 0 ? total.formattedBytes : nil
        case .performance:
            return startup.orphanCount > 0 ? "\(startup.orphanCount)" : nil
        default:
            return nil
        }
    }
}

/// Secció amb un selector segmentat a dalt (Espai i Rendiment).
struct TabbedSection<Tab: CaseIterable & Identifiable & Hashable & TabTitled, Content: View>: View
where Tab.AllCases: RandomAccessCollection {
    @Binding var selection: Tab
    let content: (Tab) -> Content

    init(selection: Binding<Tab>, @ViewBuilder content: @escaping (Tab) -> Content) {
        _selection = selection
        self.content = content
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selection) {
                ForEach(Tab.allCases) { tab in Text(tab.title).tag(tab) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .padding(.top, 12)
            .padding(.bottom, 4)
            content(selection)
                .id(selection)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

protocol TabTitled { var title: String { get } }
extension SpaceTab: TabTitled {}
extension PerformanceTab: TabTitled {}
