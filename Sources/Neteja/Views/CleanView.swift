import SwiftUI
import AppKit

/// Pantalla principal: analitza el Mac i mostra en una sola llista tot el que es pot netejar,
/// ordenat per l'espai que allibera (la paperera inclosa).
struct CleanView: View {
    @EnvironmentObject private var model: CleanerModel
    @EnvironmentObject private var startup: StartupItemsModel
    let onOpenStartup: () -> Void
    @State private var expanded = Set<CleanRowKind>()
    @State private var confirmClean = false
    @State private var confirmEmpty = false

    init(onOpenStartup: @escaping () -> Void) { self.onOpenStartup = onOpenStartup }

    enum CleanRowKind: Hashable {
        case trash
        case category(CleanCategory)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if !model.hasFullDiskAccess { FullDiskAccessBanner() }
                if let result = model.lastResult { ResultBanner(result: result) }
                if startup.orphanCount > 0 { startupTip }
                hero
                if model.phase == .done {
                    VStack(spacing: 10) {
                        ForEach(order, id: \.self) { kind in
                            switch kind {
                            case .trash: trashRow
                            case .category(let category): categoryRow(category)
                            }
                        }
                    }
                    .animation(.easeInOut(duration: 0.35), value: order)
                    .transition(.opacity)
                }
            }
            .padding(28)
            .frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .safeAreaInset(edge: .bottom) {
            if model.phase == .done && model.totalSize > 0 { bottomBar }
        }
        .confirmationDialog(confirmTitle, isPresented: $confirmClean) {
            Button("Mou a la paperera", role: .destructive) { model.trashAllSelected() }
        } message: {
            Text("Ho podràs recuperar des de la paperera fins que la buidis.")
        }
        .confirmationDialog("Vols buidar la paperera?", isPresented: $confirmEmpty) {
            Button("Buida la paperera", role: .destructive) { model.emptyTrash() }
        } message: {
            Text("S'esborrarà definitivament el que hi ha a la paperera, excepte fotos i vídeos, que Neteja no esborra mai. No es pot desfer.")
        }
    }

    // MARK: Ordre

    /// De més a menys espai; el que no té res (o no se sap) va al final, en l'ordre de sempre.
    private var order: [CleanRowKind] {
        let all: [CleanRowKind] = CleanCategory.allCases.map { .category($0) } + [.trash]
        return all.enumerated().sorted { a, b in
            let sa = size(of: a.element), sb = size(of: b.element)
            return sa == sb ? a.offset < b.offset : sa > sb
        }.map(\.element)
    }

    private func size(of kind: CleanRowKind) -> Int64 {
        switch kind {
        case .trash: return model.trashSize ?? 0
        case .category(let category): return model.size(of: category)
        }
    }

    private var reclaimable: Int64 { model.totalSize + (model.trashSize ?? 0) }

    // MARK: Capçalera

    private var hero: some View {
        HStack(spacing: 36) {
            DiskRing(disk: model.disk)
                .frame(width: 170, height: 170)
            VStack(alignment: .leading, spacing: 10) {
                Text(headline)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                Text(subheadline)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Group {
                    if model.phase == .scanning {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(model.status).foregroundStyle(.secondary)
                        }
                        .frame(height: 42)
                    } else if model.phase == .idle {
                        Button {
                            model.scan()
                        } label: {
                            Label("Analitza el Mac", systemImage: "sparkles")
                        }
                        .buttonStyle(ProminentCapsuleStyle())
                        .disabled(model.isWorking)
                    }
                }
                .padding(.top, 6)
            }
            Spacer(minLength: 0)
        }
        .padding(28)
        .card()
    }

    private var headline: String {
        switch model.phase {
        case .idle: return L("Allibera espai al teu Mac")
        case .scanning: return L("Analitzant…")
        case .done: return reclaimable > 0 ? L("%@ per recuperar", reclaimable.formattedBytes) : L("El teu Mac està net")
        }
    }

    private var subheadline: String {
        let used = Int((model.disk.usedFraction * 100).rounded())
        switch model.phase {
        case .done:
            return L("Tens el disc ple al %ld%%. Els elements segurs ja estan marcats: prem «Neteja» per moure'ls a la paperera.", used)
        default:
            return L("Tens el disc ple al %ld%%. Neteja busca restes d'apps desinstal·lades, memòries cau i registres, sense tocar mai els fitxers del sistema.", used)
        }
    }

    private var startupTip: some View {
        HStack(spacing: 12) {
            StyleIcon(style: .startup, size: 26)
            Text(P("%ld element d'inici és resta d'una app desinstal·lada.",
                   "%ld elements d'inici són restes d'apps desinstal·lades.", startup.orphanCount))
            Spacer()
            Button("Revisa", action: onOpenStartup)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.orange.opacity(0.1)))
    }

    // MARK: Files

    private func categoryRow(_ category: CleanCategory) -> some View {
        let count = model.items(in: category).count
        let isOpen = expanded.contains(.category(category))
        let waitingDownloads = category == .installers && !model.downloadsScanned
        let canExpand = count > 0
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                CheckBox(state: model.state(of: category), tint: category.tint) { model.toggle(category) }
                    .disabled(count == 0 || (model.state(of: category) == .off && !model.hasSafeItems(in: category)))
                    .opacity(count == 0 ? 0.3 : 1)
                    .help(model.hasSafeItems(in: category) ? "" : L("Revisa'ls un per un: aquí res no es marca sol."))
                StyleIcon(style: category.style, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.title).font(.headline)
                    Text(detail(for: category, count: count))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                if waitingDownloads {
                    if model.isScanningDownloads { ProgressView().controlSize(.small) }
                    Button("Revisa Baixades") { model.scanDownloads() }
                        .disabled(model.isScanningDownloads)
                        .help(L("La primera vegada macOS et demanarà permís per accedir a Baixades."))
                } else {
                    Text(count == 0 ? "—" : model.size(of: category).formattedBytes)
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(count == 0 ? .secondary : .primary)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .opacity(canExpand ? 1 : 0)
            }
            .padding(14)
            .contentShape(Rectangle())
            .onTapGesture {
                guard canExpand else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    if isOpen { expanded.remove(.category(category)) } else { expanded.insert(.category(category)) }
                }
            }
            .help(category.subtitle)

            if isOpen && canExpand {
                Divider()
                expandedContent(category)
            }
        }
        .card()
    }

    private func detail(for category: CleanCategory, count: Int) -> String {
        if count == 0 { return category.subtitle }
        let selected = model.selectedSize(in: category)
        if selected == 0 { return elementsText(count) }
        return L("%@ · %@ marcats", elementsText(count), selected.formattedBytes)
    }

    private func expandedContent(_ category: CleanCategory) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(category.subtitle).font(.caption).foregroundStyle(.secondary)
            if model.groups(for: category).contains(where: \.needsReview) {
                Text("Els elements marcats «Revisa» no se seleccionen sols: comprova'ls abans.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(model.groups(for: category)) { group in
                    if group.items.count == 1, let item = group.items.first {
                        ItemRow(item: item, title: group.name, subtitle: "\(item.location) · \(item.displayPath)", tint: category.tint)
                    } else {
                        DisclosureGroup {
                            ForEach(group.items) { item in
                                ItemRow(item: item, title: item.location, subtitle: item.displayPath, tint: category.tint)
                                    .padding(.leading, 8)
                            }
                        } label: {
                            GroupRow(group: group, tint: category.tint, symbol: category.symbol)
                        }
                    }
                }
            }
            HStack {
                Button("Marca els segurs") { model.select(.safe, in: category) }
                Button("Desmarca-ho tot") { model.select(.none, in: category) }
            }
            .controlSize(.small)
            .padding(.top, 4)
        }
        .padding(14)
    }

    private var trashRow: some View {
        let size = model.trashSize ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Color.clear.frame(width: 22, height: 22)
                StyleIcon(style: .trash, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Paperera").font(.headline)
                    Text("Buidar-la allibera l'espai de debò. Les fotos i els vídeos no s'esborren mai.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(model.trashSize == nil ? "—" : size.formattedBytes)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(size == 0 ? .secondary : .primary)
                Button("Buida…") { confirmEmpty = true }
                    .disabled(model.isWorking || size == 0)
            }
            if let notice = model.trashNotice {
                Text(notice).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 34)
            }
        }
        .padding(14)
        .card()
    }

    // MARK: Barra inferior

    private var confirmTitle: String {
        P("Vols moure %ld element (%@) a la paperera?", "Vols moure %ld elements (%@) a la paperera?",
          model.totalSelectedCount, model.totalSelectedSize.formattedBytes)
    }

    private var bottomBar: some View {
        let count = model.totalSelectedCount
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("%@ marcats", model.totalSelectedSize.formattedBytes))
                    .font(.headline)
                    .monospacedDigit()
                Text(L("%@ · es mouran a la paperera", elementsText(count)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if model.isWorking { ProgressView().controlSize(.small) }
            Button {
                confirmClean = true
            } label: {
                Label(L("Neteja %@", model.totalSelectedSize.formattedBytes), systemImage: "sparkles")
            }
            .buttonStyle(ProminentCapsuleStyle())
            .disabled(count == 0 || model.isWorking)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
