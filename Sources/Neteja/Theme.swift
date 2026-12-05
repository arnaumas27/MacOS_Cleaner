import SwiftUI
import AppKit

/// Aspecte de cada secció (icona i degradat), definit en un sol lloc i fet servir a la barra lateral,
/// a les capçaleres i a les targetes del Resum, a l'estil de Configuració del Sistema.
struct SectionStyle: Equatable {
    let symbol: String
    let fallback: String
    let top: Color
    let bottom: Color

    var colors: [Color] { [top, bottom] }
    var tint: Color { bottom }

    /// El símbol que existeix en aquesta versió de macOS.
    var resolvedSymbol: String {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil ? symbol : fallback
    }

    private static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }

    // Les quatre seccions de la barra lateral.
    static let clean = SectionStyle(symbol: "sparkles", fallback: "sparkles",
                                    top: rgb(110, 140, 255), bottom: rgb(120, 70, 235))
    static let space = SectionStyle(symbol: "chart.pie.fill", fallback: "chart.pie",
                                    top: rgb(80, 220, 235), bottom: rgb(20, 150, 200))
    static let apps = SectionStyle(symbol: "square.grid.2x2.fill", fallback: "square.grid.2x2",
                                   top: rgb(255, 120, 110), bottom: rgb(225, 50, 70))

    static let overview = SectionStyle(symbol: "gauge.with.dots.needle.bottom.50percent", fallback: "internaldrive.fill",
                                       top: rgb(90, 150, 255), bottom: rgb(40, 90, 230))
    static let leftovers = SectionStyle(symbol: "shippingbox.and.arrow.backward.fill", fallback: "shippingbox.fill",
                                        top: rgb(190, 120, 255), bottom: rgb(130, 60, 220))
    static let caches = SectionStyle(symbol: "bolt.horizontal.circle.fill", fallback: "archivebox.fill",
                                     top: rgb(80, 190, 255), bottom: rgb(20, 120, 235))
    static let logs = SectionStyle(symbol: "list.bullet.rectangle.fill", fallback: "doc.text.fill",
                                   top: rgb(255, 180, 70), bottom: rgb(245, 120, 20))
    static let developer = SectionStyle(symbol: "hammer.fill", fallback: "hammer.fill",
                                        top: rgb(70, 215, 200), bottom: rgb(10, 150, 150))
    static let installers = SectionStyle(symbol: "arrow.down.app.fill", fallback: "arrow.down.circle.fill",
                                         top: rgb(120, 200, 120), bottom: rgb(40, 150, 70))
    static let backups = SectionStyle(symbol: "iphone.gen3", fallback: "iphone",
                                      top: rgb(150, 160, 175), bottom: rgb(85, 95, 115))
    static let mail = SectionStyle(symbol: "paperclip", fallback: "envelope.fill",
                                   top: rgb(100, 170, 255), bottom: rgb(50, 110, 240))
    static let browsers = SectionStyle(symbol: "globe", fallback: "globe",
                                       top: rgb(100, 210, 255), bottom: rgb(30, 140, 220))
    static let uninstaller = SectionStyle(symbol: "xmark.bin.fill", fallback: "trash.fill",
                                          top: rgb(255, 110, 100), bottom: rgb(225, 45, 50))
    static let performance = SectionStyle(symbol: "waveform.path.ecg", fallback: "speedometer",
                                          top: rgb(90, 220, 120), bottom: rgb(30, 165, 75))
    static let startup = SectionStyle(symbol: "power", fallback: "power",
                                      top: rgb(255, 205, 70), bottom: rgb(245, 140, 20))
    static let largeFiles = SectionStyle(symbol: "doc.badge.ellipsis", fallback: "doc.fill",
                                         top: rgb(255, 120, 170), bottom: rgb(225, 50, 120))
    static let duplicates = SectionStyle(symbol: "doc.on.doc.fill", fallback: "doc.on.doc",
                                         top: rgb(130, 130, 255), bottom: rgb(80, 70, 220))
    static let analyzer = SectionStyle(symbol: "chart.pie.fill", fallback: "chart.pie",
                                       top: rgb(80, 220, 235), bottom: rgb(20, 160, 190))
    static let maintenance = SectionStyle(symbol: "wrench.and.screwdriver.fill", fallback: "wrench.fill",
                                          top: rgb(160, 165, 175), bottom: rgb(100, 105, 118))
    static let trash = SectionStyle(symbol: "trash.fill", fallback: "trash",
                                    top: rgb(160, 165, 175), bottom: rgb(100, 105, 118))
}

/// Icona quadrada arrodonida amb degradat i un reflex suau, com les de Configuració del Sistema.
struct StyleIcon: View {
    let style: SectionStyle
    var size: CGFloat = 36

    var body: some View {
        let radius = size * 0.26
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: style.colors, startPoint: .top, endPoint: .bottom))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(colors: [.white.opacity(0.28), .white.opacity(0)], startPoint: .top, endPoint: .center))
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
            )
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: style.resolvedSymbol)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.15), radius: 0.5, y: 0.5)
            )
            .compositingGroup()
            .shadow(color: style.bottom.opacity(size > 30 ? 0.3 : 0), radius: size > 30 ? 4 : 0, y: 1)
    }
}

/// Etiqueta de la barra lateral amb la icona de la secció.
struct SidebarLabel: View {
    let title: String
    let style: SectionStyle
    var trailing: String? = nil

    var body: some View {
        HStack(spacing: 9) {
            StyleIcon(style: style, size: 22)
            Text(title).lineLimit(1)
            Spacer(minLength: 4)
            if let trailing {
                Text(trailing)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 1)
    }
}

/// Estat buit o de càrrega comú a totes les seccions.
struct EmptyStateView: View {
    let style: SectionStyle
    let title: String
    let message: String
    var progress = false

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(style.tint.opacity(0.1)).frame(width: 110, height: 110)
                StyleIcon(style: style, size: 60)
            }
            if progress { ProgressView().controlSize(.small) }
            Text(title).font(.title3.weight(.semibold))
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(30)
        .transition(.opacity)
    }
}

/// Icona d'un fitxer o app carregada en segon pla (es mostra un marcador mentre arriba).
struct FileIcon: View {
    let url: URL
    var size: CGFloat = 28
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(Color.primary.opacity(0.06))
            }
        }
        .frame(width: size, height: size)
        .onAppear(perform: load)
        .onChange(of: url) { _ in image = nil; load() }
    }

    private func load() {
        if let cached = IconCache.shared.cached("\(url.path)#\(Int(size))") { image = cached; return }
        IconCache.shared.load(path: url.path, size: size) { image = $0 }
    }
}

/// Icona d'una app a partir del seu identificador; si no hi és, mostra el marcador de la secció.
struct AppIconView: View {
    let bundleID: String
    let fallback: SectionStyle
    var size: CGFloat = 30
    @State private var image: NSImage?
    @State private var missing = false

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high)
            } else if missing {
                StyleIcon(style: fallback, size: size - 2)
            } else {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous).fill(Color.primary.opacity(0.06))
            }
        }
        .frame(width: size, height: size)
        .onAppear {
            IconCache.shared.loadApp(bundleID: bundleID, size: size) { loaded in
                if let loaded { image = loaded } else { missing = true }
            }
        }
    }
}
