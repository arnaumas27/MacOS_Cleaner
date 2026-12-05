import SwiftUI
import AppKit

struct UninstallerView: View {
    @EnvironmentObject private var model: UninstallerModel
    @EnvironmentObject private var vendors: VendorLeftoversModel
    @State private var vendorShown: VendorProfile?

    init() {}

    var body: some View {
        HStack(spacing: 0) {
            appList
                .frame(width: 300)
            Divider()
            Group {
                if let profile = vendorShown, model.selectedID == nil {
                    VendorLeftoversView(profile: profile)
                } else if let app = model.selectedApp, model.isSystemApp(app) {
                    SystemAppInfoView(app: app)
                } else if let app = model.selectedApp {
                    AppDetailView(app: app)
                } else {
                    VStack(spacing: 12) {
                        StyleIcon(style: .uninstaller, size: 60)
                        Text("Desinstal·lador").font(.title2.weight(.semibold))
                        Text("Tria una app per veure'n la mida i els fitxers que ha deixat al Mac.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 320)
                        if let message = model.message {
                            Label(message, systemImage: "checkmark.seal.fill")
                                .foregroundStyle(.green)
                                .padding(.top, 8)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        }
        .task {
            if model.apps.isEmpty { model.load() }
            vendors.refresh()
        }
        .onChange(of: model.selectedID) { id in if id != nil { vendorShown = nil } }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshRunning()
        }
    }

    private func appRow(_ app: AppEntry, apple: Bool = false, system: Bool = false) -> some View {
        HStack(spacing: 10) {
            FileIcon(url: app.url, size: 30)
                .saturation(system ? 0.2 : 1)
                .opacity(system ? 0.7 : 1)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(app.name).lineLimit(1)
                    if apple && !system {
                        Image(systemName: "apple.logo").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let version = app.version {
                    Text(version).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .foregroundStyle(system ? .secondary : .primary)
            Spacer()
            if !system {
                Text(app.size > 0 ? app.size.formattedBytes : "…")
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .tag(app.url)
    }

    private var appList: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Cerca apps", text: $model.search)
                    .textFieldStyle(.plain)
                if model.isLoading { ProgressView().controlSize(.small) }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            .padding(12)

            ForEach(vendors.available) { profile in
                Button {
                    model.selectedID = nil
                    vendorShown = profile
                } label: {
                    HStack(spacing: 10) {
                        StyleIcon(style: .leftovers, size: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L("Restes de %@", profile.name)).lineLimit(1)
                            Text(vendors.scans[profile.id]?.total.formattedBytes ?? "")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.orange.opacity(vendorShown == profile ? 0.22 : 0.1)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .help(L("Restes profundes: no tens cap app d'aquest fabricant, però n'han quedat fitxers."))
            }

            List(selection: $model.selectedID) {
                Section("Apps") {
                    ForEach(model.filteredApps) { appRow($0) }
                }
                if !model.filteredAppleApps.isEmpty {
                    Section("Apps d'Apple") {
                        ForEach(model.filteredAppleApps) { appRow($0, apple: true) }
                    }
                }
                if !model.filteredSystemApps.isEmpty {
                    Section("Apps del sistema (no es poden treure)") {
                        ForEach(model.filteredSystemApps) { appRow($0, apple: true, system: true) }
                    }
                }
            }
            .listStyle(.inset)

            HStack {
                Text(L("%ld apps · %@", model.apps.count, model.apps.reduce(Int64(0)) { $0 + $1.size }.formattedBytes))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.load()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Actualitza la llista")
                .disabled(model.isLoading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }
}

struct AppDetailView: View {
    @EnvironmentObject private var model: UninstallerModel
    let app: AppEntry
    @State private var confirm = false
    @State private var confirmForce = false
    @State private var confirmServices = false

    init(app: AppEntry) { self.app = app }

    private var total: Int64 { app.size + model.selectedRelatedSize }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if model.isRunning(app) { runningBanner.padding(.horizontal, 20).padding(.top, 14) }
            if !AppUninstaller.isRemovableApp(app) {
                Text("Aquesta app no es pot desinstal·lar des d'aquí.")
                    .foregroundStyle(.secondary)
                    .padding(.top, 14)
            }
            List {
                Section {
                    HStack(spacing: 12) {
                        CheckBox(state: .on, tint: .red) {}
                            .disabled(true)
                        FileIcon(url: app.url, size: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Aplicació")
                            Text(app.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Text(app.size.formattedBytes).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                }
                Section {
                    if model.isLoadingRelated {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Buscant fitxers relacionats…").foregroundStyle(.secondary)
                        }
                    } else if model.related.isEmpty {
                        Text("No s'han trobat fitxers relacionats a la teva Biblioteca.").foregroundStyle(.secondary)
                    } else {
                        ForEach(model.related) { file in
                            HStack(spacing: 12) {
                                CheckBox(state: model.relatedSelection.contains(file.url) ? .on : .off, tint: .red) { model.toggle(file) }
                                FileIcon(url: file.url, size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(file.location)
                                        if file.review { Badge(text: L("Revisa"), color: .orange) }
                                        if file.needsAdmin { Badge(text: L("Admin"), color: .purple) }
                                    }
                                    Text(file.displayPath)
                                        .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Text(file.size.formattedBytes).monospacedDigit().foregroundStyle(.secondary)
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([file.url])
                                } label: {
                                    Image(systemName: "magnifyingglass.circle")
                                }
                                .buttonStyle(.borderless)
                                .help("Mostra al Finder")
                            }
                            .padding(.vertical, 3)
                        }
                    }
                } header: {
                    Text("Fitxers relacionats")
                }
            }
            .listStyle(.inset)
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .confirmationDialog(L("Vols desinstal·lar %@?", app.name), isPresented: $confirm) {
            Button("Desinstal·la", role: .destructive) { model.uninstall(app) }
        } message: {
            Text(P("L'app i %ld fitxer relacionat (%@) es mouran a la paperera. Si l'app és de l'App Store o del sistema, potser et demanarà la contrasenya.", "L'app i %ld fitxers relacionats (%@) es mouran a la paperera. Si l'app és de l'App Store o del sistema, potser et demanarà la contrasenya.", model.relatedSelection.count, total.formattedBytes))
        }
    }

    private var header: some View {
        HStack(spacing: 16) {
            FileIcon(url: app.url, size: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.title2.weight(.semibold)).lineLimit(1)
                Text([app.version.map { L("Versió %@", $0) }, app.bundleID].compactMap { $0 }.joined(separator: " · "))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(total.formattedBytes)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("en total").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
    }

    private var runningBanner: some View {
        let quitting = model.quittingURL == app.url
        let failed = model.quitFailedURL == app.url
        let services = model.adminServices?.url == app.url ? model.adminServices?.result : nil
        // El text va a dalt i els botons a sota: en una sola fila, el text (que pot ocupar diverses línies)
        // feia que la fila demanés una alçada enorme i desplaçava tota la finestra.
        return VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(services != nil
                     ? L("%@ es torna a obrir sola: la reinicien serveis del sistema. Per aturar-los cal la contrasenya d'administrador.", app.name)
                     : failed
                     ? L("%@ no s'ha tancat. Potser té un diàleg obert o canvis sense desar.", app.name)
                     : L("%@ està oberta. Tanca-la abans de desinstal·lar-la.", app.name))
                    .lineLimit(3)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            HStack(spacing: 10) {
                if quitting {
                    ProgressView().controlSize(.small)
                    Text(model.quitStatus ?? L("Tancant…")).foregroundStyle(.secondary).lineLimit(2)
                } else if services != nil {
                    Button("Atura els serveis…") { confirmServices = true }
                    Button("Força la sortida…", role: .destructive) { confirmForce = true }
                } else if failed {
                    Button("Torna-ho a provar") { model.quit(app) }
                    Button("Força la sortida…", role: .destructive) { confirmForce = true }
                } else {
                    Button("Tanca l'app") { model.quit(app) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog(L("Vols aturar els serveis de %@?", app.name), isPresented: $confirmServices) {
            Button("Atura els serveis") { model.stopAdminServices(app) }
        } message: {
            Text(L("macOS et demanarà la contrasenya d'administrador. S'aturaran fins que reiniciïs: %@", (services?.needAdmin.map(\.label) ?? []).joined(separator: ", ")))
        }
        .confirmationDialog(L("Vols forçar la sortida de %@?", app.name), isPresented: $confirmForce) {
            Button("Força la sortida", role: .destructive) { model.forceQuit(app) }
        } message: {
            Text("L'app es tancarà a l'instant i es perdran els canvis que no hagis desat.")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.1)))
    }

    private var bottomBar: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("%@ a recuperar", total.formattedBytes)).font(.headline).monospacedDigit()
                Text(P("L'app i %ld fitxer relacionat · es mouran a la paperera", "L'app i %ld fitxers relacionats · es mouran a la paperera", model.relatedSelection.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.isWorking { ProgressView().controlSize(.small) }
            Button {
                confirm = true
            } label: {
                Label("Desinstal·la", systemImage: "trash")
            }
            .buttonStyle(ProminentCapsuleStyle(colors: [Color.red.opacity(0.8), Color.red]))
            .disabled(model.isWorking || model.isLoadingRelated || model.isRunning(app) || !AppUninstaller.isRemovableApp(app))
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

struct SystemAppInfoView: View {
    let app: AppEntry

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    FileIcon(url: app.url, size: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name).font(.title2.weight(.semibold))
                        Text(L("App del sistema · %@", app.bundleID)).font(.callout).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Label("Per què no es pot desinstal·lar", systemImage: "lock.shield.fill")
                        .font(.headline)
                        .foregroundStyle(.orange)
                    Text("Les apps que porta macOS (Mail, Música, TV, Podcasts, Notícies, Borsa, Mapes, Escacs…) viuen al volum del sistema, que està segellat i és de només lectura. Per treure-les caldria desactivar la Protecció de la integritat del sistema (SIP), cosa que deixa el Mac menys protegit, i tornarien a aparèixer amb la següent actualització de macOS.")
                        .fixedSize(horizontal: false, vertical: true)
                    Text("A més, no ocupen espai al teu disc de dades: esborrar-les no alliberaria pràcticament res.")
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(.secondary)
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                VStack(alignment: .leading, spacing: 10) {
                    Label("Què pots fer", systemImage: "eye.slash.fill").font(.headline)
                    Text("• Treu-la del Dock: clic secundari a la icona › Opcions › Elimina del Dock.")
                    Text("• Al Launchpad, agrupa les apps que no facis servir en una carpeta (arrossega'n una sobre una altra).")
                    Text("• Si l'app té dades grans (per exemple, la biblioteca de Música o els vídeos de TV), les pots esborrar des de la mateixa app.")
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
            }
            .padding(24)
        }
    }
}

/// Llista de restes d'un fabricant del qual ja no hi ha cap app («Restes profundes»).
struct VendorLeftoversView: View {
    @EnvironmentObject private var vendors: VendorLeftoversModel
    let profile: VendorProfile
    @State private var confirm = false

    var body: some View {
        let scan = vendors.scans[profile.id]
        let selected = vendors.selectedItems(profile)
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                StyleIcon(style: .leftovers, size: 50)
                VStack(alignment: .leading, spacing: 3) {
                    Text(L("Restes de %@", profile.name)).font(.title2.weight(.semibold)).lineLimit(1)
                    Text("No tens cap app d'aquest fabricant instal·lada. Això és el que n'ha quedat al Mac.")
                        .font(.callout).foregroundStyle(.secondary).lineLimit(2)
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
                Text((scan?.total ?? 0).formattedBytes)
                    .font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            Divider()
            if let message = vendors.message {
                Text(message)
                    .font(.callout)
                    .lineLimit(8)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.green.opacity(0.08))
            }
            List {
                if let running = scan?.running, !running.isEmpty {
                    Text(L("S'aturaran: %@", running.joined(separator: ", "))).font(.caption).foregroundStyle(.orange)
                }
                ForEach(scan?.items ?? []) { item in
                    HStack(spacing: 12) {
                        CheckBox(state: vendors.selection.contains(item.url) && item.blocked == nil ? .on : .off, tint: .orange) {
                            vendors.toggle(item)
                        }
                        .disabled(item.blocked != nil)
                        FileIcon(url: item.url, size: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(item.url.lastPathComponent).lineLimit(1)
                                if item.review { Badge(text: L("Revisa"), color: .orange) }
                                if item.needsAdmin { Badge(text: L("Admin"), color: .purple) }
                                if item.blocked != nil { Badge(text: L("Protegit"), color: .green) }
                            }
                            Text(item.displayPath).font(.caption).foregroundStyle(.secondary)
                                .lineLimit(1).truncationMode(.middle)
                        }
                        Spacer()
                        Text(item.size.formattedBytes).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .help(item.blocked.map { L("No es toca perquè %@", $0) } ?? item.url.path)
                }
                if let receipts = scan?.receipts, !receipts.isEmpty {
                    Toggle(isOn: $vendors.forgetReceipts) {
                        Text(P("Oblida %ld registre d'instal·lació (pkgutil)", "Oblida %ld registres d'instal·lació (pkgutil)", receipts.count))
                    }
                    .help(receipts.joined(separator: "\n"))
                }
            }
            .listStyle(.inset)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("%@ marcats", vendors.selectedSize(profile).formattedBytes)).font(.headline).monospacedDigit()
                    Text(L("%@ · es mouran a la paperera", elementsText(selected.count))).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if vendors.isWorking || vendors.isScanning { ProgressView().controlSize(.small) }
                Button { confirm = true } label: { Label("Mou a la paperera", systemImage: "trash") }
                    .buttonStyle(ProminentCapsuleStyle(colors: SectionStyle.leftovers.colors))
                    .disabled(vendors.isWorking || (selected.isEmpty && !(vendors.forgetReceipts && !(scan?.receipts.isEmpty ?? true))))
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
        .confirmationDialog(L("Vols treure les restes de %@?", profile.name), isPresented: $confirm) {
            Button("Mou a la paperera", role: .destructive) { vendors.remove(profile) }
        } message: {
            Text(L("Es tancaran els processos del fabricant que quedin oberts, s'aturaran els seus serveis i %@ es mouran a la paperera. Per al que és del sistema, macOS et demanarà la contrasenya. Oblidar els registres d'instal·lació no es pot desfer, però no afecta res més.", elementsText(selected.count)))
        }
    }
}
