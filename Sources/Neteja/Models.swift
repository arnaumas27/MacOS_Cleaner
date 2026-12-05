import SwiftUI

enum CleanCategory: String, CaseIterable, Identifiable, Hashable, Sendable {
    case leftovers, caches, logs, developer, installers, browsers, mail, backups

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leftovers: return L("Residus d'apps")
        case .caches: return L("Memòria cau")
        case .logs: return L("Registres")
        case .developer: return L("Desenvolupament")
        case .installers: return L("Instal·ladors")
        case .browsers: return L("Navegadors")
        case .mail: return L("Adjunts de Mail")
        case .backups: return L("Còpies de l'iPhone")
        }
    }

    var subtitle: String {
        switch self {
        case .leftovers: return L("Fitxers i carpetes que han deixat apps que ja no tens instal·lades.")
        case .caches: return L("Fitxers temporals que les apps tornen a crear quan els necessiten.")
        case .logs: return L("Registres d'activitat i informes d'errors antics.")
        case .developer: return L("Dades derivades d'Xcode, simuladors i memòries cau d'eines.")
        case .installers: return L("Imatges de disc (.dmg), paquets (.pkg, .xip) i .zip d'apps que queden a Baixades un cop instal·lades.")
        case .browsers: return L("Memòria cau dels perfils de Chrome, Brave, Edge i Arc. El navegador la torna a crear.")
        case .mail: return L("Còpies dels adjunts que has obert des de Mail. Els correus i els adjunts originals no es toquen.")
        case .backups: return L("Còpies de seguretat d'iPhone i iPad fetes amb el Finder. Revisa-les: poden ser l'única còpia d'un dispositiu.")
        }
    }

    var style: SectionStyle {
        switch self {
        case .leftovers: return .leftovers
        case .caches: return .caches
        case .logs: return .logs
        case .developer: return .developer
        case .installers: return .installers
        case .browsers: return .browsers
        case .mail: return .mail
        case .backups: return .backups
        }
    }

    var symbol: String { style.resolvedSymbol }
    var tint: Color { style.tint }
}

enum Confidence: Sendable {
    /// Segur: es preselecciona.
    case safe
    /// Cal que l'usuari ho revisi: no es preselecciona mai.
    case review
}

struct CleanItem: Identifiable, Hashable, Sendable {
    let url: URL
    var id: URL { url }
    let location: String
    let groupKey: String
    let groupName: String
    let category: CleanCategory
    let confidence: Confidence
    let note: String?
    var ownerID: String? = nil
    var inUse: Bool = false
    var size: Int64 = 0

    var displayPath: String {
        url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
    }
}

struct ItemGroup: Identifiable {
    let id: String
    let name: String
    let items: [CleanItem]

    var size: Int64 { items.reduce(0) { $0 + $1.size } }
    var needsReview: Bool { items.contains { $0.confidence == .review } }
    var inUse: Bool { items.contains { $0.inUse } }
    var ownerID: String? { items.first(where: { $0.ownerID != nil })?.ownerID }
    var locationsSummary: String { Set(items.map(\.location)).sorted().joined(separator: ", ") }
}

enum CheckState { case on, off, mixed }

struct CleanResult: Sendable {
    var trashed = Set<URL>()
    var freed: Int64 = 0
    var failures: [String] = []
}

struct DiskInfo: Equatable {
    var total: Int64
    var free: Int64
    var used: Int64 { max(total - free, 0) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current() -> DiskInfo {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        return DiskInfo(total: Int64(values?.volumeTotalCapacity ?? 0),
                        free: values?.volumeAvailableCapacityForImportantUsage ?? 0)
    }
}

extension Int64 {
    var formattedBytes: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}

func elementsText(_ n: Int) -> String { P("%ld element", "%ld elements", n) }
