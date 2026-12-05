import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct NetejaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = CleanerModel()
    @StateObject private var uninstaller = UninstallerModel()
    @StateObject private var performance = PerformanceModel()
    @StateObject private var startup = StartupItemsModel()
    @StateObject private var largeFiles = LargeFilesModel()
    @StateObject private var duplicates = DuplicatesModel()
    @StateObject private var analyzer = SpaceAnalyzerModel()
    @StateObject private var maintenance = MaintenanceModel()
    @StateObject private var vendors = VendorLeftoversModel()

    init() {
        // En obrir l'app, sempre a la pantalla principal.
        UserDefaults.standard.set(SidebarItem.clean.rawValue, forKey: SidebarItem.storageKey)
    }

    var body: some Scene {
        WindowGroup(Text(verbatim: "Neteja")) {
            ContentView()
                .environmentObject(model)
                .environmentObject(uninstaller)
                .environmentObject(performance)
                .environmentObject(startup)
                .environmentObject(largeFiles)
                .environmentObject(duplicates)
                .environmentObject(analyzer)
                .environmentObject(maintenance)
                .environmentObject(vendors)
                .frame(minWidth: 940, minHeight: 620)
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(before: .sidebar) {
                ForEach(SidebarItem.allCases, id: \.self) { item in
                    Button(item.title) { UserDefaults.standard.set(item.rawValue, forKey: SidebarItem.storageKey) }
                        .keyboardShortcut(item.shortcut, modifiers: .command)
                }
                Divider()
            }
            CommandMenu(L("Anàlisi")) {
                Button("Torna a analitzar") { model.scan() }
                    .keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}
