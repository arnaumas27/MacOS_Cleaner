import Foundation

/// Decideix a qui pertany una entrada de ~/Library a partir del seu nom.
enum Identity {
    case bundleID(String)
    case name(String)
    case ignore

    private static let strippedExtensions: Set<String> = ["plist", "savedstate", "binarycookies", "log", "txt"]

    /// Primers components habituals d'un identificador de paquet (com.empresa.app).
    private static let tlds: Set<String> = [
        "com", "org", "net", "io", "app", "dev", "co", "me", "ai", "sh", "so", "tv", "fm", "gg", "cc", "info", "pro", "biz", "xyz", "tech",
        "cat", "es", "fr", "de", "it", "pt", "uk", "nl", "be", "ch", "at", "se", "no", "dk", "fi", "pl", "cz", "sk", "hu", "ro", "gr", "ie",
        "ru", "ua", "by", "lt", "lv", "ee", "si", "hr", "rs", "bg", "tr", "il", "ae", "in", "jp", "cn", "kr", "tw", "hk", "sg", "vn", "th",
        "id", "my", "ph", "au", "nz", "ca", "us", "mx", "br", "ar", "cl", "za", "eu", "ly", "to", "im", "ag", "ws", "li", "lu", "edu", "name"
    ]

    /// Carpetes del sistema o compartides que mai s'han de tocar, encara que no siguin "com.apple.*".
    static let systemNames: Set<String> = [
        "addressbook", "callhistorydb", "callhistorytransactions", "clouddocs", "cloudkit", "crashreporter", "knowledge", "mobilesync",
        "icloud", "dock", "fileprovider", "animoji", "accounts", "syncservices", "icdd", "networkserviceproxy", "familycircle",
        "geoservices", "askpermission", "appstore", "storeassets", "bluetooth", "coreparsec", "dmd", "identityservices",
        "videosubscriptions", "passkit", "metadata", "quicklook", "spotlight", "siri", "sirittspreferences", "contacts", "calendars",
        "mail", "safari", "photos", "music", "tv", "podcasts", "books", "notes", "reminders", "maps", "news", "stocks", "weather",
        "messages", "findmy", "shortcuts", "freeform", "facetime", "homekit", "home", "screentime", "diagnosticreports", "logs",
        "caches", "cache", "temporaryitems", "assistant", "assistants", "sharedfilelist", "ubiquity", "containers", "cachedelete",
        "coresimulator", "gamekit", "nsurlsessiond", "keychains", "languagemodeling", "biome", "coreduet", "imagekit", "sharing",
        "telephony", "translation", "wallpaper", "weatherkit", "trial", "mobiledocuments", "intelligence", "personalization",
        "differentialprivacy", "cloudphotos", "homeenergy", "sensorkit", "finance", "journal", "passwords", "iconservices",
        "audiounitcache", "applicationsupport", "preferences", "launchagents", "group", "fontregistry", "fonts", "colorpickers",
        "compositions", "inputmethods", "keyboardlayouts", "spelling", "speech", "sounds", "voices", "voicetrigger", "suggestions",
        "studentclass", "mobilemeaccounts", "photoslibrary", "coredata", "coreaudio", "ckpersona", "remotemanagement", "managedclient"
    ]

    /// Fabricants que sovint instal·len eines de línia d'ordres (no .app): sempre cal revisar-ho.
    private static let reviewVendors: Set<String> = [
        "org.python", "org.homebrew", "org.nodejs", "com.jetbrains", "io.flutter", "org.r-project", "com.oracle", "net.java",
        "org.gpgtools", "com.github", "io.github", "org.chromium", "org.sparkle-project", "org.gnu", "org.macports", "com.docker"
    ]

    static func identify(_ raw: String, allowNames: Bool) -> Identity {
        var name = raw
        let ext = (raw as NSString).pathExtension.lowercased()
        if strippedExtensions.contains(ext) { name = (raw as NSString).deletingPathExtension }
        guard !name.isEmpty, !name.hasPrefix(".") else { return .ignore }
        if isApple(name) || systemNames.contains(normalize(name)) { return .ignore }
        if let id = bundleID(from: name) {
            return isApple(id) ? .ignore : .bundleID(id)
        }
        return allowNames ? .name(name) : .ignore
    }

    /// Converteix "TEAMID.com.empresa.app", "group.com.empresa.app" o "com.empresa.app.<UUID>" en "com.empresa.app".
    static func bundleID(from name: String) -> String? {
        var s = name
        if s.range(of: "^[A-Z0-9]{10}\\.", options: .regularExpression) != nil { s = String(s.dropFirst(11)) }
        for prefix in ["group.", "systemgroup."] where s.lowercased().hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count))
        }
        var parts = s.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, let first = parts.first?.lowercased(), tlds.contains(first) else { return nil }
        guard parts.allSatisfy({ $0.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil }) else { return nil }
        if parts.count > 2, let last = parts.last, last.range(of: "^[0-9A-Fa-f-]{12,}$", options: .regularExpression) != nil {
            parts.removeLast()
        }
        return parts.joined(separator: ".")
    }

    static func isApple(_ s: String) -> Bool {
        let l = s.lowercased()
        return l.hasPrefix("com.apple") || l.contains("com.apple.") || l.contains(".com.apple")
            || l.hasPrefix("group.com.apple") || l.hasPrefix("systemgroup.") || l.hasPrefix("is.workflow")
            || l.hasPrefix("apple") || l.hasPrefix("com.apple")
    }

    static func isReviewVendor(_ id: String) -> Bool {
        let parts = id.lowercased().split(separator: ".")
        guard parts.count >= 2 else { return false }
        return reviewVendors.contains(parts.prefix(2).joined(separator: "."))
    }

    static func normalize(_ s: String) -> String {
        String(s.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    static func groupKey(for id: String) -> String {
        id.lowercased().split(separator: ".").prefix(3).joined(separator: ".")
    }

    private static let genericWords: Set<String> = [
        "client", "app", "mac", "macos", "osx", "desktop", "helper", "agent", "launcher", "main", "beta", "stable", "release", "gui"
    ]

    /// "com.spotify.client" -> "Spotify", "us.zoom.xos" -> "Xos" -> millor que res.
    static func prettyName(for id: String) -> String {
        var parts = id.split(separator: ".").map(String.init)
        if !parts.isEmpty { parts.removeFirst() }
        while parts.count > 1, let last = parts.last, genericWords.contains(last.lowercased()) { parts.removeLast() }
        guard var name = parts.last, !name.isEmpty else { return id }
        if name == name.lowercased() { name = name.prefix(1).uppercased() + name.dropFirst() }
        return name
    }
}

enum LaunchAgentInfo {
    static func program(_ dict: [String: Any]) -> String? {
        let raw = (dict["Program"] as? String) ?? (dict["ProgramArguments"] as? [String])?.first
        guard let raw, !raw.isEmpty else { return nil }
        return (raw as NSString).expandingTildeInPath
    }
}
