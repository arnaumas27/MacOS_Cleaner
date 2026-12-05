import SwiftUI
import AppKit

struct GroupRow: View {
    @EnvironmentObject private var model: CleanerModel
    let group: ItemGroup
    let tint: Color
    let symbol: String

    init(group: ItemGroup, tint: Color, symbol: String) {
        self.group = group
        self.tint = tint
        self.symbol = symbol
    }

    var body: some View {
        HStack(spacing: 12) {
            CheckBox(state: model.state(of: group), tint: tint) { model.toggle(group) }
            GroupIcon(ownerID: group.ownerID, symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(group.name).font(.body.weight(.medium)).lineLimit(1)
                    if group.needsReview { Badge(text: L("Revisa"), color: .orange) }
                    if group.inUse { Badge(text: L("En ús"), color: .secondary) }
                }
                Text(elementsText(group.items.count) + " · " + group.locationsSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Text(group.size.formattedBytes)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

struct GroupIcon: View {
    let ownerID: String?
    let symbol: String
    let tint: Color

    var body: some View {
        if let ownerID {
            AppIconView(bundleID: ownerID, fallback: SectionStyle(symbol: symbol, fallback: symbol, top: tint.opacity(0.75), bottom: tint), size: 30)
        } else {
            IconTile(symbol: symbol, tint: tint, size: 28)
        }
    }
}

struct ItemRow: View {
    @EnvironmentObject private var model: CleanerModel
    let item: CleanItem
    let title: String
    let subtitle: String
    let tint: Color

    init(item: CleanItem, title: String, subtitle: String, tint: Color) {
        self.item = item
        self.title = title
        self.subtitle = subtitle
        self.tint = tint
    }

    var body: some View {
        HStack(spacing: 12) {
            CheckBox(state: model.selection.contains(item.url) ? .on : .off, tint: tint) { model.toggle(item) }
            FileIcon(url: item.url, size: 28)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).lineLimit(1)
                    if item.confidence == .review { Badge(text: L("Revisa"), color: .orange) }
                    if item.inUse { Badge(text: L("En ús"), color: .secondary) }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Text(item.size.formattedBytes)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            } label: {
                Image(systemName: "magnifyingglass.circle")
            }
            .buttonStyle(.borderless)
            .help("Mostra al Finder")
        }
        .padding(.vertical, 3)
        .help(item.note ?? item.displayPath)
        .contextMenu {
            Button("Mostra al Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Copia el camí") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.url.path, forType: .string)
            }
        }
    }
}
