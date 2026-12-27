import Foundation

/// Odczytywanie właściciela z nazwy pliku.
enum Names {
    private static let endings = [".plist", ".savedstate", ".binarycookies", ".lockfile", ".shipit", ".sfl2", ".sfl3", ".sfl4", ".sfl5"]
    private static let domains: Set<String> = [
        "com", "org", "net", "io", "app", "co", "eu", "us", "de", "pl", "ch", "me", "dev", "ai", "fr", "uk", "ru", "it", "se", "nl", "cz",
        "in", "be", "at", "info", "tv", "gg", "xyz", "im", "br", "jp", "cn", "is", "no", "fi", "es", "pt", "ca", "au", "nz", "tech", "sh",
        "so", "to", "cc", "biz", "mobi", "software", "studio", "games", "site", "page", "one", "id", "ua", "hu", "ro", "sk", "dk", "kr", "tw",
    ]

    struct Owner { var id: String; var team: String?; var group: Bool }

    /// „ABCDE12345.group.com.firma.Program.plist” → identyfikator, zespół, czy grupa.
    static func owner(_ name: String) -> Owner {
        var s = String(name.drop { $0 == "." })
        var cut = true
        while cut {
            cut = false
            for e in endings where s.lowercased().hasSuffix(e) && s.count > e.count { s.removeLast(e.count); cut = true }
        }
        // Preferences/ByHost: identyfikator.UUID
        if let r = s.range(of: #"\.[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$"#, options: .regularExpression) { s.removeSubrange(r) }
        var team: String?
        if let r = s.range(of: #"^[A-Z0-9]{10}\."#, options: .regularExpression) { team = String(s[r].dropLast()); s.removeSubrange(r) }
        var group = false
        for p in ["group.", "groups."] where s.lowercased().hasPrefix(p) { s.removeFirst(p.count); group = true }
        return Owner(id: s.lowercased(), team: team, group: group)
    }

    /// „com.apple.WebKit.GPU+com.firma.program”: pamięć podręczna stron, którą macOS prowadzi dla programu.
    static func webKitClient(_ name: String) -> String? {
        guard name.hasPrefix("com.apple.WebKit."), let plus = name.firstIndex(of: "+") else { return nil }
        let client = String(name[name.index(after: plus)...])
        return isIdentifier(client) && !Guardian.isApple(client) ? client : nil
    }

    static func isIdentifier(_ s: String) -> Bool {
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 2 && !parts.contains { $0.isEmpty } && domains.contains(parts[0].lowercased()) && !s.contains("/")
    }

    /// Pierwsze dwa człony: „com.firma”.
    static func vendor(_ id: String) -> String { id.split(separator: ".").prefix(2).joined(separator: ".").lowercased() }

    static func plain(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }) }

    /// Nazwy zbyt ogólne, żeby cokolwiek po nich poznać.
    static let generic: Set<String> = ["app", "launcher", "game", "helper", "electron", "main", "player", "updater", "support", "data", "default",
                                       "unity", "java", "settings", "profile", "application", "client", "desktop", "launch", "run", "start"]
    static let helpers = ["updater", "helper", "installer", "uninstaller", "launcher", "agent", "daemon", "reporter", "crash-reporter", "crashpad", "extension", "widget", "login", "shipit", "autoupdate"]
    static let genericIDs: Set<String> = ["com.github.electron", "com.electron.app", "org.sparkle-project.sparkle", "com.yourcompany.app",
                                          "com.apple.applet", "com.company.product", "com.defaultcompany"]

    /// Biblioteki i narzędzia używane przez wiele programów: ich ustawień nie przypisujemy nikomu na pewno.
    static func isShared(_ id: String) -> Bool {
        ["com.github.electron", "org.sparkle-project.", "com.qtproject", "org.swift.", "com.google.keystone", "com.google.googleupdater",
         "io.branch", "io.sentry", "com.crashlytics"].contains { id.hasPrefix($0) }
    }
}
