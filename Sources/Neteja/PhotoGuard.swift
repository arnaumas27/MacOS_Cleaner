import Foundation
import UniformTypeIdentifiers

/// Regla absoluta de Neteja: MAI es mou a la paperera ni s'esborra cap foto ni cap vídeo.
/// Totes les vies que treuen fitxers (neteja, desinstal·lador, fitxers grans, duplicats, analitzador,
/// elements d'inici i ordres d'administrador) passen per `PhotoGuard.check` just abans d'actuar.
enum PhotoGuard {
    /// Formats de foto, RAW, Live Photo i vídeo.
    static let mediaExtensions: Set<String> = [
        "jpg", "jpeg", "heic", "heif", "png", "gif", "tif", "tiff", "bmp", "webp", "raw", "dng", "cr2", "cr3", "nef",
        "arw", "orf", "rw2", "raf", "srw", "pef", "psd", "mov", "mp4", "m4v", "avi", "3gp", "aae"
    ]
    /// Dins de ~/Library les apps guarden icones i miniatures en PNG/GIF: allà només es bloquegen els formats
    /// de càmera i vídeo (una foto de debò), perquè la neteja de memòries cau continuï funcionant.
    static let cameraExtensions: Set<String> = [
        "jpg", "jpeg", "heic", "heif", "raw", "dng", "cr2", "cr3", "nef", "arw", "orf", "rw2", "raf", "srw", "pef",
        "mov", "mp4", "m4v", "avi", "3gp", "aae"
    ]
    static let libraryExtensions: Set<String> = ["photoslibrary", "photolibrary", "aplibrary", "migratedphotolibrary"]
    static let libraryNames: Set<String> = ["Photo Booth Library"]

    private static var home: String { NSHomeDirectory() }

    /// Comprovació ràpida (sense llegir el disc): ~/Pictures, biblioteques de fotos i fitxers de foto o vídeo.
    static func isProtected(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if path == home + "/Pictures" || path.hasPrefix(home + "/Pictures/") { return true }
        for component in url.standardizedFileURL.pathComponents {
            let ext = (component as NSString).pathExtension.lowercased()
            if libraryExtensions.contains(ext) || libraryNames.contains(component) { return true }
        }
        return isMediaFile(url, strict: !path.hasPrefix(home + "/Library/"))
    }

    static func isMediaFile(_ url: URL, strict: Bool) -> Bool {
        let ext = url.pathExtension.lowercased()
        if (strict ? mediaExtensions : cameraExtensions).contains(ext) { return true }
        guard strict, !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .movie)
    }

    /// Comprovació completa abans d'actuar: si és una carpeta, es revisa tot el que conté.
    /// Retorna el motiu pel qual no es pot tocar, o nil si no hi ha cap foto ni vídeo.
    static func check(_ url: URL) -> String? {
        guard selfTestPassed else { return L("la protecció de fotos no s'ha pogut verificar") }
        if isProtected(url) { return L("és una foto, un vídeo o una fototeca") }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return nil }
        // Les apps porten imatges com a recursos interns: no són fotos de l'usuari.
        if url.pathExtension.lowercased() == "app" { return nil }
        let strict = !url.standardizedFileURL.path.hasPrefix(home + "/Library/")
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil, options: [],
                                                              errorHandler: { _, _ in true }) else {
            return L("no s'ha pogut comprovar si conté fotos")
        }
        for case let file as URL in enumerator {
            let name = file.lastPathComponent
            if libraryExtensions.contains(file.pathExtension.lowercased()) || libraryNames.contains(name) {
                return L("conté una fototeca (%@)", name)
            }
            if isMediaFile(file, strict: strict) { return L("conté fotos o vídeos (%@)", name) }
        }
        return nil
    }

    /// Prova amb camins d'exemple que la protecció funciona. Si falla, Neteja no deixa treure res.
    static let selfTestPassed: Bool = {
        let h = NSHomeDirectory()
        let blocked = [
            h + "/Pictures/foto.txt", h + "/Pictures", h + "/Documents/vacances.JPG", h + "/Downloads/IMG_0001.heic",
            h + "/Desktop/video.mov", h + "/Documents/Photos Library.photoslibrary",
            h + "/Documents/Photos Library.photoslibrary/originals/A/x.dat", h + "/Movies/Photo Booth Library",
            h + "/Library/Containers/x/Data/IMG_1.jpeg", h + "/Documents/raw/DSC_1.NEF", h + "/Documents/a.dng", h + "/Documents/clip.mp4"
        ]
        let allowed = [h + "/Library/Caches/com.example.app", h + "/Documents/informe.pdf", h + "/Library/Caches/x/icon.png"]
        return blocked.allSatisfy { isProtected(URL(fileURLWithPath: $0)) }
            && allowed.allSatisfy { !isProtected(URL(fileURLWithPath: $0)) }
    }()
}
