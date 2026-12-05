import SwiftUI
import AppKit

struct PerformanceView: View {
    @EnvironmentObject private var model: PerformanceModel
    @State private var sortByMemory = false
    @State private var toQuit: ProcessEntry?

    init() {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SectionHeader(symbol: SectionStyle.performance, title: L("Rendiment"),
                              subtitle: L("Com va el Mac ara mateix: memòria, processador, bateria i els processos que més gasten."))

                ForEach(model.tips, id: \.self) { tip in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "lightbulb.fill").foregroundStyle(.yellow)
                        Text(tip).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.yellow.opacity(0.12)))
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 16)], spacing: 16) {
                    memoryCard
                    swapCard
                    cpuCard
                    batteryCard
                }

                processList
            }
            .padding(24)
            .frame(maxWidth: 1000)
            .frame(maxWidth: .infinity)
        }
        .onAppear { model.start() }
        .onDisappear { model.stop() }
        .confirmationDialog(L("Vols tancar %@?", toQuit?.name ?? L("l'app")), isPresented: Binding(get: { toQuit != nil }, set: { if !$0 { toQuit = nil } })) {
            Button("Tanca", role: .destructive) {
                if let entry = toQuit { model.quit(entry) }
                toQuit = nil
            }
        } message: {
            Text("Es demanarà a l'app que es tanqui com si triessis Sortir al menú. Si hi tens canvis sense desar, l'app te'ls demanarà.")
        }
    }

    // MARK: Targetes

    private var memoryCard: some View {
        StatCard(symbol: "memorychip", tint: .purple, title: L("Memòria"),
                 value: L("%@ de %@", model.memory.used.formattedBytes, model.memory.total.formattedBytes),
                 fraction: model.memory.usedFraction,
                 detail: L("Pressió: %@ · Apps %@ · Comprimida %@", model.memory.pressureText, model.memory.appMemory.formattedBytes, model.memory.compressed.formattedBytes),
                 warning: model.memory.pressureLevel >= 2)
    }

    private var swapCard: some View {
        let fraction = model.memory.swapTotal > 0 ? Double(model.memory.swapUsed) / Double(model.memory.swapTotal) : 0
        return StatCard(symbol: "arrow.left.arrow.right", tint: .indigo, title: L("Memòria d'intercanvi"),
                        value: model.memory.swapUsed.formattedBytes, fraction: fraction,
                        detail: L("Espai de disc que fa servir el Mac quan s'acaba la memòria."),
                        warning: model.memory.swapUsed > 2 * 1_073_741_824)
    }

    private var cpuCard: some View {
        let first = model.load.first ?? 0
        let cores = Double(SystemStats.cpuCount)
        let text = model.load.map { String(format: "%.2f", $0) }.joined(separator: " · ")
        return StatCard(symbol: "cpu", tint: .blue, title: L("Processador"),
                        value: L("%ld%% de càrrega", Int((min(first / cores, 1) * 100).rounded())),
                        fraction: min(first / cores, 1),
                        detail: L("Càrrega 1/5/15 min: %@ · %ld nuclis · Encès fa %@", text, SystemStats.cpuCount, model.uptime.uptimeText),
                        warning: first > cores)
    }

    @ViewBuilder
    private var batteryCard: some View {
        if let battery = model.battery {
            let parts = [battery.cycleCount.map { L("%ld cicles", $0) },
                         battery.health.map { L("Salut %ld%%", $0) },
                         battery.onAC ? (battery.isCharging ? L("Carregant") : L("Connectat")) : L("Amb bateria")].compactMap { $0 }
            StatCard(symbol: battery.isCharging ? "battery.100.bolt" : "battery.75", tint: .green, title: L("Bateria"),
                     value: "\(battery.percent)%", fraction: Double(battery.percent) / 100,
                     detail: parts.joined(separator: " · "),
                     warning: (battery.health ?? 100) < 80)
        } else {
            StatCard(symbol: "powerplug", tint: .green, title: L("Alimentació"), value: L("Sense bateria"), fraction: 1,
                     detail: L("Encès fa %@", model.uptime.uptimeText), warning: false)
        }
    }

    // MARK: Processos

    private var processList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Processos que més gasten").font(.headline)
                Spacer()
                Picker("", selection: $sortByMemory) {
                    Text("CPU").tag(false)
                    Text("Memòria").tag(true)
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            if let message = model.message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
            VStack(spacing: 0) {
                let list = sortByMemory ? model.topMemory : model.topCPU
                ForEach(Array(list.enumerated()), id: \.element.pid) { index, entry in
                    if index > 0 { Divider() }
                    ProcessRow(entry: entry, canQuit: model.canQuit(entry)) { toQuit = entry }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .card()
            Text("La CPU es mesura com `ps`: 100% equival a un nucli sencer.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}

struct ProcessRow: View {
    let entry: ProcessEntry
    let canQuit: Bool
    let onQuit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let url = entry.bundleURL {
                    FileIcon(url: url, size: 26)
                } else {
                    Image(systemName: "gearshape").resizable().scaledToFit().padding(5).foregroundStyle(.secondary)
                }
            }
            .frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name).lineLimit(1)
                Text("PID \(entry.pid)" + (entry.isOwnedByUser ? "" : " · " + L("sistema")))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .help(entry.path)
            Spacer()
            Text(String(format: "%.1f%%", entry.cpu))
                .monospacedDigit()
                .frame(width: 70, alignment: .trailing)
            Text(entry.memory.formattedBytes)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .trailing)
            if canQuit {
                Button("Tanca", action: onQuit).controlSize(.small)
            } else {
                Color.clear.frame(width: 52, height: 1)
            }
        }
        .padding(.vertical, 6)
    }
}

struct StatCard: View {
    let symbol: String
    let tint: Color
    let title: String
    let value: String
    let fraction: Double
    let detail: String
    let warning: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                IconTile(symbol: symbol, tint: tint, size: 30)
                Text(title).font(.headline)
                Spacer()
                if warning { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .monospacedDigit()
            ProgressView(value: max(0, min(fraction, 1)))
                .tint(warning ? .orange : tint)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .padding(18)
        .card()
    }
}

/// Capçalera comuna de les seccions noves.
struct SectionHeader<Trailing: View>: View {
    let style: SectionStyle
    let title: String
    let subtitle: String
    let trailing: Trailing

    init(symbol style: SectionStyle, title: String, subtitle: String, @ViewBuilder trailing: () -> Trailing) {
        self.style = style
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            StyleIcon(style: style, size: 50)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.title2, design: .rounded).weight(.semibold))
                Text(subtitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .help(subtitle)
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            trailing.fixedSize()
        }
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(symbol style: SectionStyle, title: String, subtitle: String) {
        self.init(symbol: style, title: title, subtitle: subtitle) { EmptyView() }
    }
}
