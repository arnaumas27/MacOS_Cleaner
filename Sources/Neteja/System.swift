import AppKit

enum FileSizer {
    private static let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]

    /// Biblioteques que macOS protegeix amb un permís propi (Fotos, Música, TV…). Llegir-ne el contingut fa
    /// aparèixer el diàleg «Neteja vol accedir a la fototeca», així que no s'hi entra mai.
    private static let privateExtensions: Set<String> = ["photoslibrary", "musiclibrary", "tvlibrary", "photolibrary", "aplibrary", "migratedphotolibrary"]
    private static let privateNames: Set<String> = ["Photo Booth Library"]

    static func isPrivateLibrary(_ url: URL) -> Bool {
        privateExtensions.contains(url.pathExtension.lowercased()) || privateNames.contains(url.lastPathComponent)
    }

    static func allocatedSize(of url: URL) -> Int64 {
        var ignored = false
        return allocatedSize(of: url, containsMedia: &ignored)
    }

    /// Mida i, de pas, si a dins hi ha fotos o vídeos (per no oferir mai de moure-ho a la paperera).
    static func allocatedSize(of url: URL, containsMedia: inout Bool) -> Int64 {
        if isPrivateLibrary(url) { containsMedia = true; return 0 }
        let strict = !url.standardizedFileURL.path.hasPrefix(NSHomeDirectory() + "/Library/")
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue {
            if PhotoGuard.isMediaFile(url, strict: strict) { containsMedia = true }
            return size(of: url)
        }
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [],
                                                              errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let file as URL in enumerator {
            if isPrivateLibrary(file) {
                containsMedia = true
                enumerator.skipDescendants()
                continue
            }
            if !containsMedia, PhotoGuard.isMediaFile(file, strict: strict) { containsMedia = true }
            total += size(of: file)
        }
        return total
    }

    private static func size(of url: URL) -> Int64 {
        guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true else { return 0 }
        return Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
    }
}

enum Trasher {
    private static var home: String { NSHomeDirectory() }
    static var trashURL: URL { URL(fileURLWithPath: home).appendingPathComponent(".Trash", isDirectory: true) }

    /// Última línia de defensa: només es pot moure a la paperera el que viu dins de ~/Library (mai una carpeta
    /// de primer nivell com ~/Library/Caches) o dins de les memòries cau d'eines conegudes. Mai res d'Apple.
    static func isSafe(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if Identity.isApple(url.lastPathComponent) { return false }
        if path.contains("/../") { return false }
        if path.hasPrefix(home + "/Library/") {
            return path.dropFirst(home.count + 1).split(separator: "/").count >= 3
        }
        // Fitxers solts de Baixades (instal·ladors), mai la carpeta sencera ni res de dins de subcarpetes.
        if path.hasPrefix(home + "/Downloads/") {
            return path.dropFirst(home.count + 1).split(separator: "/").count == 2
        }
        for root in [home + "/.npm/", home + "/.gradle/"] where path.hasPrefix(root) {
            return path.dropFirst(home.count + 1).split(separator: "/").count >= 2
        }
        return false
    }

    static func trash(_ items: [CleanItem]) -> CleanResult {
        var result = CleanResult()
        for item in items {
            guard isSafe(item.url) else {
                result.failures.append(L("%@: ubicació protegida", item.displayPath))
                continue
            }
            if let reason = PhotoGuard.check(item.url) {
                result.failures.append(L("%@: no es toca perquè %@", item.displayPath, reason))
                continue
            }
            do {
                try FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
                result.trashed.insert(item.url)
                result.freed += item.size
            } catch {
                result.failures.append("\(item.displayPath): \(error.localizedDescription)")
            }
        }
        return result
    }

    static func trashSize() -> Int64? {
        guard (try? FileManager.default.contentsOfDirectory(atPath: trashURL.path)) != nil else { return nil }
        return FileSizer.allocatedSize(of: trashURL)
    }

    enum EmptyOutcome { case done, keptPhotos(Int), noAccess }

    /// Esborra el contingut de la paperera, però MAI les fotos ni els vídeos: aquests s'hi queden.
    static func emptyTrashDirectly() -> EmptyOutcome {
        guard let contents = try? FileManager.default.contentsOfDirectory(at: trashURL, includingPropertiesForKeys: nil, options: []) else {
            return .noAccess
        }
        var kept = 0
        for url in contents {
            if PhotoGuard.check(url) != nil { kept += 1; continue }
            try? FileManager.default.removeItem(at: url)
        }
        return kept > 0 ? .keptPhotos(kept) : .done
    }

    /// Sense accés directe a la paperera, es demana al Finder. Abans es comprova (amb el Finder) que no hi
    /// hagi cap foto ni vídeo: si n'hi ha, no es buida i es diu a l'usuari que ho faci ell.
    @MainActor
    static func emptyTrashWithFinder() -> Bool {
        var error: NSDictionary?
        let list = NSAppleScript(source: "tell application \"Finder\" to get POSIX path of (every item of entire contents of trash as alias list)")?
            .executeAndReturnError(&error)
        guard error == nil, let list else { return false }
        var paths: [String] = []
        if list.numberOfItems > 0 {
            for i in 1...list.numberOfItems { if let p = list.atIndex(i)?.stringValue { paths.append(p) } }
        } else if let single = list.stringValue {
            paths.append(single)
        }
        let hasMedia = paths.contains { path in
            let url = URL(fileURLWithPath: path)
            return PhotoGuard.isMediaFile(url, strict: true)
                || PhotoGuard.libraryExtensions.contains(url.pathExtension.lowercased())
                || PhotoGuard.libraryNames.contains(url.lastPathComponent)
        }
        guard !hasMedia, PhotoGuard.selfTestPassed else { return false }
        NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&error)
        return error == nil
    }
}

enum Permissions {
    /// Llegir la base de dades TCC només és possible amb Accés complet al disc.
    static func hasFullDiskAccess() -> Bool {
        let path = NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db"
        if let handle = FileHandle(forReadingAtPath: path) {
            try? handle.close()
            return true
        }
        return false
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// Memòria cau d'icones. Les icones es carreguen fora del fil principal i es redueixen a la mida de pantalla
/// una sola vegada, perquè les llistes llargues es moguin sense salts.
final class IconCache: @unchecked Sendable {
    static let shared = IconCache()
    private let cache = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "neteja.icons", qos: .userInitiated, attributes: .concurrent)

    init() { cache.countLimit = 800 }

    func cached(_ key: String) -> NSImage? { cache.object(forKey: key as NSString) }

    func load(path: String, size: CGFloat, completion: @escaping (NSImage) -> Void) {
        let key = "\(path)#\(Int(size))"
        if let image = cached(key) { completion(image); return }
        queue.async {
            let icon = NSWorkspace.shared.icon(forFile: path)
            let image = Self.downscale(icon, to: size)
            self.cache.setObject(image, forKey: key as NSString)
            DispatchQueue.main.async { completion(image) }
        }
    }

    func loadApp(bundleID: String, size: CGFloat, completion: @escaping (NSImage?) -> Void) {
        queue.async {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self.load(path: url.path, size: size) { completion($0) }
        }
    }

    private static func downscale(_ image: NSImage, to points: CGFloat) -> NSImage {
        let pixels = points * 2
        let target = NSSize(width: pixels, height: pixels)
        let out = NSImage(size: NSSize(width: points, height: points))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(pixels), pixelsHigh: Int(pixels), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return image }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: target), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        rep.size = NSSize(width: points, height: points)
        out.addRepresentation(rep)
        return out
    }
}
