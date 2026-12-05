import SwiftUI
import AppKit

struct IconTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 36

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(LinearGradient(colors: [tint.opacity(0.75), tint], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(.white)
            )
            .shadow(color: tint.opacity(0.25), radius: 3, y: 1.5)
    }
}

struct CheckBox: View {
    let state: CheckState
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .foregroundStyle(state == .off ? Color.secondary : tint)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var symbol: String {
        switch state {
        case .on: return "checkmark.circle.fill"
        case .mixed: return "minus.circle.fill"
        case .off: return "circle"
        }
    }
}

struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
            .foregroundStyle(color)
    }
}

struct ProminentCapsuleStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    let colors: [Color]

    init(colors: [Color] = [Color(red: 0.33, green: 0.47, blue: 1.0), Color(red: 0.60, green: 0.36, blue: 0.98)]) {
        self.colors = colors
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .padding(.vertical, 11)
            .background(Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)))
            .shadow(color: colors.last!.opacity(isEnabled ? 0.35 : 0), radius: 10, y: 4)
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07))
            )
            .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

struct DiskRing: View {
    let disk: DiskInfo

    private var colors: [Color] {
        disk.usedFraction > 0.9 ? [.orange, .red] : [Color(red: 0.33, green: 0.47, blue: 1.0), .purple]
    }

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: 16)
            Circle()
                .trim(from: 0, to: disk.usedFraction)
                .stroke(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(disk.free.formattedBytes)
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("lliures")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(L("de %@", disk.total.formattedBytes))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .animation(.easeInOut(duration: 0.8), value: disk)
    }
}

struct FullDiskAccessBanner: View {
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "lock.shield.fill")
                .font(.title2)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text("Dona a Neteja accés complet al disc")
                    .font(.headline)
                Text("Sense aquest permís no es poden veure tots els residus (per exemple, els contenidors d'apps). Activa Neteja a Configuració del Sistema › Privacitat i seguretat › Accés complet al disc i torna a analitzar.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Obre la configuració") { Permissions.openFullDiskAccessSettings() }
                .controlSize(.large)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.orange.opacity(0.1)))
    }
}

struct ResultBanner: View {
    @EnvironmentObject private var model: CleanerModel
    let result: CleanResult
    @State private var confirmEmpty = false

    init(result: CleanResult) { self.result = result }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "checkmark.seal.fill")
                .font(.title2)
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 4) {
                Text(L("S'han mogut %@ a la paperera", result.freed.formattedBytes))
                    .font(.headline)
                Text(result.failures.isEmpty
                     ? L("Buida la paperera per alliberar l'espai de debò. Fins aleshores, ho pots recuperar.")
                     : P("%ld element no s'ha pogut moure. Passa el ratolí per sobre per veure'n el motiu.", "%ld elements no s'han pogut moure. Passa el ratolí per sobre per veure'n el motiu.", result.failures.count))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help(result.failures.joined(separator: "\n"))
            }
            Spacer(minLength: 8)
            Button("Buida la paperera") { confirmEmpty = true }
                .controlSize(.large)
                .disabled(model.isWorking)
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.green.opacity(0.1)))
        .confirmationDialog("Vols buidar la paperera?", isPresented: $confirmEmpty) {
            Button("Buida la paperera", role: .destructive) { model.emptyTrash() }
        } message: {
            Text("S'esborrarà definitivament el que hi ha a la paperera, excepte fotos i vídeos, que Neteja no esborra mai. No es pot desfer.")
        }
    }
}
