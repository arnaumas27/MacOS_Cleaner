import SwiftUI
import AppKit

private let dateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.locale = AppLocale.current
    f.dateStyle = .medium
    f.timeStyle = .none
    return f
}()

/// Barra inferior comuna per moure elements a la paperera.
struct TrashBar: View {
    let size: Int64
    let count: Int
    let style: SectionStyle
    let working: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("%@ marcats", size.formattedBytes)).font(.headline).monospacedDigit()
                Text(L("%@ · es mouran a la paperera", elementsText(count))).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if working { ProgressView().controlSize(.small) }
            Button(action: action) {
                Label("Mou a la paperera", systemImage: "trash")
            }
            .buttonStyle(ProminentCapsuleStyle(colors: style.colors))
            .disabled(count == 0 || working)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

private func revealButton(_ url: URL) -> some View {
    Button {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    } label: {
        Image(systemName: "magnifyingglass.circle")
    }
    .buttonStyle(.borderless)
    .help("Mostra al Finder")
}

// MARK: - Fitxers grans

struct LargeFilesView: View {
    @EnvironmentObject private var model: LargeFilesModel
    @State private var confirm = false

    init() {}

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(symbol: SectionStyle.largeFiles, title: L("Fitxers grans i antics"),
                          subtitle: L("Els fitxers més grans de la teva carpeta d'inici (sense ~/Library). Les biblioteques de Fotos i les apps compten com un sol element.")) {
                VStack(alignment: .trailing, spacing: 6) {
                    if model.scanned {
                        Text(model.totalSize.formattedBytes)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    Button {
                        model.scan()
                    } label: {
                        Label(model.scanned ? L("Torna a buscar") : L("Busca"), systemImage: "magnifyingglass")
                    }
                    .disabled(model.isScanning)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            HStack(spacing: 16) {
                Picker("Mida mínima", selection: $model.threshold) {
                    ForEach(LargeFilesModel.thresholds, id: \.1) { Text($0.0).tag($0.1) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                Toggle("Només els que no has obert fa més de 6 mesos", isOn: $model.onlyOld)
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            Divider()
            if let result = model.lastResult { ResultBanner(result: result).padding(.horizontal, 20).padding(.top, 14) }
            content
        }
        .safeAreaInset(edge: .bottom) {
            if model.scanned && !model.visible.isEmpty {
                TrashBar(size: model.selectedSize, count: model.selectedFiles.count, style: .largeFiles, working: model.isWorking) { confirm = true }
            }
        }
        .task { if !model.scanned { model.scan() } }
        .confirmationDialog(P("Vols moure %ld element (%@) a la paperera?", "Vols moure %ld elements (%@) a la paperera?", model.selectedFiles.count, model.selectedSize.formattedBytes), isPresented: $confirm) {
            Button("Mou a la paperera", role: .destructive) { model.trashSelected() }
        } message: {
            Text("Són fitxers teus: revisa'ls bé. Els podràs recuperar des de la paperera fins que la buidis.")
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isScanning {
            EmptyStateView(style: .largeFiles, title: L("Buscant fitxers grans…"), message: model.status, progress: true)
        } else if model.visible.isEmpty {
            EmptyStateView(style: .largeFiles, title: model.scanned ? L("No hi ha fitxers tan grans") : L("Encara no s'ha buscat"),
                           message: L("Prova amb una mida mínima més petita o treu el filtre de fitxers antics."))
        } else {
            List(model.visible) { file in
                HStack(spacing: 12) {
                    CheckBox(state: model.selection.contains(file.url) ? .on : .off, tint: SectionStyle.largeFiles.tint) { model.toggle(file) }
                    FileIcon(url: file.url, size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(file.url.lastPathComponent).lineLimit(1)
                            if file.isOld() { Badge(text: L("Antic"), color: .orange) }
                            if file.isPackage { Badge(text: L("Paquet"), color: .secondary) }
                        }
                        Text(file.displayPath).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Text(file.referenceDate.map { L("Obert: %@", dateFormatter.string(from: $0)) } ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(file.size.formattedBytes).monospacedDigit().frame(width: 80, alignment: .trailing)
                    revealButton(file.url)
                }
                .padding(.vertical, 3)
            }
            .listStyle(.inset)
        }
    }
}

// MARK: - Duplicats

struct DuplicatesView: View {
    @EnvironmentObject private var model: DuplicatesModel
    @State private var confirm = false

    init() {}

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(symbol: SectionStyle.duplicates, title: L("Duplicats"),
                          subtitle: L("Fitxers idèntics (mateix contingut) d'1 MB o més a Escriptori, Documents, Baixades, Pel·lícules i Música. Es marquen totes les còpies menys la més antiga.")) {
                VStack(alignment: .trailing, spacing: 6) {
                    if model.scanned {
                        Text(model.totalWasted.formattedBytes)
                            .font(.system(size: 22, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                        Text("repetits").font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        model.scan()
                    } label: {
                        Label(model.scanned ? L("Torna a buscar") : L("Busca"), systemImage: "magnifyingglass")
                    }
                    .disabled(model.isScanning)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            Divider()
            if let result = model.lastResult { ResultBanner(result: result).padding(.horizontal, 20).padding(.top, 14) }
            content
        }
        .safeAreaInset(edge: .bottom) {
            if model.scanned && !model.groups.isEmpty {
                TrashBar(size: model.selectedSize, count: model.selectedFiles.count, style: .duplicates, working: model.isWorking) { confirm = true }
            }
        }
        .task { if !model.scanned { model.scan() } }
        .confirmationDialog(P("Vols moure %ld duplicat (%@) a la paperera?", "Vols moure %ld duplicats (%@) a la paperera?", model.selectedFiles.count, model.selectedSize.formattedBytes), isPresented: $confirm) {
            Button("Mou a la paperera", role: .destructive) { model.trashSelected() }
        } message: {
            Text("De cada grup sempre se'n conserva com a mínim una còpia. Ho podràs recuperar des de la paperera.")
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.isScanning {
            EmptyStateView(style: .duplicates, title: L("Buscant duplicats…"), message: model.status, progress: true)
        } else if model.groups.isEmpty {
            EmptyStateView(style: .duplicates, title: model.scanned ? L("Cap duplicat") : L("Encara no s'ha buscat"),
                           message: model.scanned ? L("No hi ha fitxers repetits d'1 MB o més.") : L("Prem «Busca» per començar."))
        } else {
            List {
                ForEach(model.groups) { group in
                    Section {
                        ForEach(Array(group.files.enumerated()), id: \.element.url) { index, file in
                            HStack(spacing: 12) {
                                CheckBox(state: model.selection.contains(file.url) ? .on : .off, tint: SectionStyle.duplicates.tint) {
                                    model.toggle(file, in: group)
                                }
                                FileIcon(url: file.url, size: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(file.url.lastPathComponent).lineLimit(1)
                                        if index == 0 { Badge(text: L("Més antic"), color: .green) }
                                    }
                                    Text(file.displayPath).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                Text(file.created.map { dateFormatter.string(from: $0) } ?? "").font(.caption).foregroundStyle(.secondary)
                                revealButton(file.url)
                            }
                            .padding(.vertical, 2)
                        }
                    } header: {
                        Text(L("%ld còpies de %@ · %@ repetits", group.files.count, group.size.formattedBytes, group.wasted.formattedBytes))
                    }
                }
            }
            .listStyle(.inset)
        }
    }
}

// MARK: - Analitzador d'espai

struct SpaceAnalyzerView: View {
    @EnvironmentObject private var model: SpaceAnalyzerModel
    @State private var toTrash: SpaceNode?

    init() {}

    var body: some View {
        VStack(spacing: 0) {
            SectionHeader(symbol: SectionStyle.analyzer, title: L("Analitzador d'espai"),
                          subtitle: L("On és l'espai del disc. Fes clic en una carpeta per entrar-hi.")) {
                HStack {
                    Button("Carpeta d'inici") { model.startAtHome() }
                    Button("Tot el disc") { model.startAtRoot() }
                    Button {
                        model.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Torna a calcular")
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            breadcrumb
            if model.isLoading {
                ProgressView(value: model.progress).padding(.horizontal, 24).padding(.bottom, 6)
            }
            Divider()
            if let result = model.lastResult { ResultBanner(result: result).padding(.horizontal, 20).padding(.top, 14) }
            if model.children.isEmpty && !model.isLoading {
                EmptyStateView(style: .analyzer, title: L("Carpeta buida"), message: L("No hi ha res que es pugui llegir aquí."))
            } else {
                List(model.children) { node in row(node) }
                    .listStyle(.inset)
            }
        }
        .task { if model.children.isEmpty { model.load() } }
        .confirmationDialog(L("Vols moure «%@» a la paperera?", toTrash?.url.lastPathComponent ?? ""), isPresented: Binding(get: { toTrash != nil }, set: { if !$0 { toTrash = nil } })) {
            Button("Mou a la paperera", role: .destructive) {
                if let node = toTrash { model.trash(node) }
                toTrash = nil
            }
        } message: {
            if let node = toTrash {
                Text(L("%@ (%@) es mourà a la paperera. Ho podràs recuperar fins que la buidis.", node.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), node.size.formattedBytes))
            }
        }
    }

    private var breadcrumb: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(model.path.enumerated()), id: \.offset) { index, url in
                    if index > 0 { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
                    Button(index == 0 ? (url.path == "/" ? L("Disc") : L("Inici")) : url.lastPathComponent) { model.goTo(index: index) }
                        .buttonStyle(.borderless)
                        .fontWeight(index == model.path.count - 1 ? .semibold : .regular)
                }
                Spacer()
                Text(model.total.formattedBytes).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 10)
        }
    }

    private func row(_ node: SpaceNode) -> some View {
        let fraction = model.total > 0 ? Double(node.size) / Double(model.total) : 0
        return HStack(spacing: 12) {
            FileIcon(url: node.url, size: 26)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(node.url.lastPathComponent).lineLimit(1)
                    if node.isDirectory { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.07))
                        Capsule()
                            .fill(LinearGradient(colors: SectionStyle.analyzer.colors, startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(2, geo.size.width * fraction))
                    }
                }
                .frame(height: 6)
            }
            Text(node.isPrivate ? "" : (node.done ? String(format: "%.1f%%", fraction * 100) : "…"))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 50, alignment: .trailing)
            Text(node.isPrivate ? L("Privat") : (node.done ? node.size.formattedBytes : "…"))
                .monospacedDigit()
                .foregroundStyle(node.isPrivate ? .secondary : .primary)
                .help(node.isPrivate ? L("No s'analitza per privadesa: macOS demanaria permís per accedir a la fototeca o a la biblioteca.") : "")
                .frame(width: 80, alignment: .trailing)
            revealButton(node.url)
            if model.canTrash(node) {
                Button {
                    toTrash = node
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help("Mou a la paperera")
                .disabled(model.isLoading || model.isWorking)
            } else {
                Color.clear.frame(width: 16, height: 1)
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
        .onTapGesture(count: 1) { if node.isDirectory { model.open(node.url) } }
    }
}
