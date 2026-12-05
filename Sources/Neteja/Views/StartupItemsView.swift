import SwiftUI
import AppKit

struct StartupItemsView: View {
    @EnvironmentObject private var model: StartupItemsModel
    @State private var toDisable: StartupItem?

    init() {}

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(symbol: SectionStyle.startup, title: L("Elements d'inici"),
                          subtitle: L("Programes que s'obren sols en engegar el Mac o en segon pla. Els que apunten a un programa que ja no existeix són restes d'apps desinstal·lades.")) {
                VStack(alignment: .trailing, spacing: 6) {
                    Button("Ítems d'inici del sistema…") { StartupItems.openLoginItemsSettings() }
                    Button {
                        model.load()
                    } label: {
                        Label("Actualitza", systemImage: "arrow.clockwise")
                    }
                    .disabled(model.isLoading)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            Divider()
            if let message = model.message {
                Label(message, systemImage: "info.circle")
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.accentColor.opacity(0.08))
            }
            content
        }
        .task { if model.items.isEmpty { model.load() } }
        .confirmationDialog(L("Vols desactivar %@?", toDisable?.ownerName ?? ""), isPresented: Binding(get: { toDisable != nil }, set: { if !$0 { toDisable = nil } })) {
            Button("Desactiva", role: .destructive) {
                if let item = toDisable { model.disable(item) }
                toDisable = nil
            }
        } message: {
            if let item = toDisable {
                Text(item.scope.needsAdmin
                     ? L("S'aturarà «%@» i el fitxer %@ es mourà a la paperera. Com que és a /Library, macOS et demanarà la contrasenya d'administrador.", item.label, item.url.path)
                     : L("S'aturarà «%@» i el fitxer %@ es mourà a la paperera.", item.label, item.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")))
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading && model.items.isEmpty {
            EmptyStateView(style: .startup, title: L("Buscant elements d'inici…"), message: L("Revisant LaunchAgents i LaunchDaemons."), progress: true)
        } else if model.items.isEmpty {
            EmptyStateView(style: .startup, title: L("Cap element d'inici de tercers"), message: L("Només hi ha els serveis d'Apple, que no es toquen."))
        } else {
            List {
                let orphans = model.items.filter(\.isOrphan)
                if !orphans.isEmpty {
                    Section {
                        ForEach(orphans) { row($0) }
                    } header: {
                        Text(L("Restes d'apps desinstal·lades (%ld)", orphans.count))
                    }
                }
                Section {
                    ForEach(model.items.filter { !$0.isOrphan }) { row($0) }
                } header: {
                    Text("Actius")
                }
            }
            .listStyle(.inset)
        }
    }

    private func row(_ item: StartupItem) -> some View {
        HStack(spacing: 12) {
            Group {
                if let app = item.appURL {
                    FileIcon(url: app, size: 28)
                } else {
                    StyleIcon(style: .startup, size: 26)
                }
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.ownerName).font(.body.weight(.medium)).lineLimit(1)
                    if item.isOrphan { Badge(text: L("Orfe"), color: .orange) }
                    Badge(text: item.isLoaded ? L("Carregat") : L("Aturat"), color: item.isLoaded ? .green : .secondary)
                    if item.scope.needsAdmin { Badge(text: L("Admin"), color: .purple) }
                }
                Text(item.scope.title + " · " + item.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let program = item.program {
                    Text(item.programExists ? program : L("No existeix: %@", program))
                        .font(.caption)
                        .foregroundStyle(item.programExists ? Color.secondary : Color.orange)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer()
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: {
                Image(systemName: "magnifyingglass.circle")
            }
            .buttonStyle(.borderless)
            .help("Mostra el fitxer al Finder")
            Button("Desactiva") { toDisable = item }
                .disabled(model.isWorking)
        }
        .padding(.vertical, 4)
        .help(item.url.path)
    }
}
