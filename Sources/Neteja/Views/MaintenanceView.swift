import SwiftUI

struct MaintenanceView: View {
    @EnvironmentObject private var model: MaintenanceModel
    @State private var toRun: MaintenanceAction?

    init() {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeader(symbol: SectionStyle.maintenance, title: L("Manteniment"),
                              subtitle: L("Tasques puntuals per quan alguna cosa no va bé. No cal fer-les sovint: macOS ja es manté sol."))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 16) {
                    ForEach(MaintenanceAction.allCases) { action in card(action) }
                }
            }
            .padding(24)
            .frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .task { model.loadPreviews() }
        .confirmationDialog(toRun?.title ?? "", isPresented: Binding(get: { toRun != nil }, set: { if !$0 { toRun = nil } })) {
            Button("Executa") {
                if let action = toRun { model.run(action) }
                toRun = nil
            }
        } message: {
            Text(toRun?.confirmation ?? "")
        }
    }

    private func card(_ action: MaintenanceAction) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                IconTile(symbol: action.symbol, tint: action.tint, size: 32)
                Text(action.title).font(.headline)
                Spacer()
                if action.needsAdmin { Badge(text: L("Admin"), color: .purple) }
            }
            Text(action.explanation)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let preview = model.previews[action] {
                Text(preview).font(.caption.weight(.medium)).foregroundStyle(action.tint)
            }
            if let result = model.results[action] {
                Text(result.text)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(result.ok ? Color.green : Color.orange)
                    .textSelection(.enabled)
                    .lineLimit(8)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
            }
            Spacer(minLength: 0)
            HStack {
                if !action.isAvailable {
                    Text(action == .homebrew ? L("Homebrew no està instal·lat.") : L("Cal tenir Xcode instal·lat."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.running.contains(action) { ProgressView().controlSize(.small) }
                Button("Executa") { toRun = action }
                    .disabled(!action.isAvailable || model.running.contains(action))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .padding(18)
        .card()
    }
}
