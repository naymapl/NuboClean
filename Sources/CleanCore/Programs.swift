import Foundation

/// Składa rozrzucone resztki w programy: jeden program, jeden wiersz na liście.
/// Tylko porządkuje widok. O tym, co wolno usunąć, decyduje Guardian.
enum Programs {
    struct Known { let name: String; var note = ""; var isGame = false }

    /// Klucz wspólny dla wszystkich śladów. `names`: identyfikatory („com.firma.program”) i proste nazwy folderów.
    static func keys(for names: Set<String>) -> [String: String] {
        var out: [String: String] = [:], bases: Set<String> = []
        let folders = Set(names.filter { !Names.isIdentifier($0) })
        for n in names {
            if let k = alias(n) { out[n] = k; continue }
            guard Names.isIdentifier(n) else { out[n] = n; continue }
            let parts = n.split(separator: ".").map(String.init), hosted = ["github", "gitlab"].contains(parts[1])
            let vendor = hosted ? "" : Names.plain(parts[1])
            // Folder nazwany jak program albo jak firma: „Roblox” i „com.roblox.RobloxPlayer”.
            let products = parts.dropFirst(hosted ? 3 : 2).map(Names.plain).filter { $0.count >= 3 && !isGeneric($0) }
            if let f = products.first(where: folders.contains) ?? (folders.contains(vendor) ? vendor : nil)
                ?? (vendor.count >= 6 ? folders.filter { $0.hasPrefix(vendor) }.min() : nil) {
                out[n] = alias(f) ?? f
                continue
            }
            let length = hosted ? 4 : 3
            let base = parts.count >= 3 && !hosted && isGeneric(Names.plain(parts[2])) ? parts.prefix(2) : parts.prefix(length)
            out[n] = base.joined(separator: ".")
            bases.insert(out[n]!)
        }
        // „com.firma.programKanal” dołącza do „com.firma.program”.
        for (n, k) in out where bases.contains(k) {
            if let head = bases.filter({ $0.split(separator: ".").count >= 3 && k.hasPrefix($0) }).min(by: { $0.count < $1.count }) { out[n] = head }
        }
        return out
    }

    /// Nazwa do pokazania, gdy programu nie ma w spisie: „RobloxPlayer” → „Roblox Player”.
    static func pretty(_ fileName: String, key: String) -> String {
        guard Names.isIdentifier(key) else { return fileName }
        let parts = key.split(separator: ".").map(String.init), last = parts.last!
        // Nazwa pliku zachowuje wielkie litery, identyfikator już nie.
        let written = fileName.range(of: last, options: .caseInsensitive).map { String(fileName[$0]) } ?? last
        let spaced = written.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression)
            .replacingOccurrences(of: "[-_]+", with: " ", options: .regularExpression)
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    static func known(_ key: String) -> Known? { list[key] }

    private static func isGeneric(_ s: String) -> Bool {
        Names.generic.contains(s) || ["helper", "uninstallerhelper", "installer", "mac", "macos", "osx", "agent", "daemon", "shared"].contains(s)
    }

    private static func alias(_ n: String) -> String? {
        if Names.isIdentifier(n) { return prefixes.first { n == $0.0 || n.hasPrefix($0.0 + ".") || $0.0.hasSuffix(".") && n.hasPrefix($0.0) }?.1 }
        return loose.contains(n) ? common : nil
    }

    static let common = "wspolne"
    /// Foldery bez właściciela, tworzone przez biblioteki.
    private static let loose: Set<String> = ["default", "profile", "localstate", "crashpad", "crashpadmetricsactivepma", "cef", "firebaseheartbeat", "googleheartbeatstorage", "monogame"]

    private static let prefixes: [(String, String)] = [
        ("com.github.electron", common), ("com.qtproject", common), ("io.branch", common), ("io.sentry", common), ("com.crashlytics", common),
        ("org.sparkle-project.", common), ("org.swift.", common), ("com.telemetrydeck", common),
        ("com.google", "google"), ("com.microsoft", "microsoft"), ("app.zen-browser", "zen"), ("ch.protonmail", "protonmail"),
        ("com.macsourceports.gzselaco", "selacoea"), ("io.github.gothamor.vcs-launcher", "vcsrecomp"), ("com.bluestacks", "bluestacks"),
    ]

    private static let list: [String: Known] = [
        common: Known(name: L("Wspólne składniki programów"), note: L("Używa ich wiele programów naraz, lepiej je zostawić")),
        "selacoea": Known(name: "Selaco", isGame: true), "vcsrecomp": Known(name: "GTA: Vice City Stories (VCSRecomp)", isGame: true),
        "diasurgical": Known(name: "DevilutionX (Diablo)", isGame: true), "openjo": Known(name: "OpenJO (Jedi Outcast)", isGame: true),
        "feralinteractive": Known(name: L("Feral Interactive (gry)"), isGame: true), "sourceengine": Known(name: L("Source Engine (gry Valve)"), isGame: true),
        "zdoom": Known(name: "ZDoom (Doom)", isGame: true), "roblox": Known(name: "Roblox", note: L("Gra: dzienniki i ustawienia"), isGame: true),
        "dhewm3": Known(name: "dhewm3 (Doom 3)", isGame: true), "runicgames": Known(name: "Runic Games (Torchlight)", isGame: true),
        "zen": Known(name: "Zen"), "net.imput.helium": Known(name: "Helium"), "protonmail": Known(name: "Proton Mail"), "windows95": Known(name: "Windows 95"),
        "google": Known(name: "Google"), "microsoft": Known(name: "Microsoft"), "com.teamviewer": Known(name: "TeamViewer", note: L("Narzędzia pomocnicze")),
        "com.seriflabs.affinityphoto": Known(name: "Affinity Photo"), "com.openai.chat": Known(name: "ChatGPT"), "edrlabthoriumreader": Known(name: "Thorium Reader"),
        "org.chromium.chromium": Known(name: "Chromium"), "com.codeweavers.crossover": Known(name: "CrossOver"),
        "com.rebellioninteractive.sniperelite4": Known(name: "Sniper Elite 4", isGame: true), "com.carx-tech.carxdr2": Known(name: "CarX Drift Racing 2", isGame: true),
        "com.carxtech.sr": Known(name: "CarX Street", isGame: true), "com.naturalmotion.customstreetracer2": Known(name: "CSR Racing 2", isGame: true),
        "se.househou.untitled-goose-game": Known(name: "Untitled Goose Game", isGame: true), "com.gameloft.asphalt9mac": Known(name: "Asphalt 9", isGame: true),
        "com.gameloft.asphalt8arcade": Known(name: "Asphalt 8", isGame: true), "com.hg.wreckfest": Known(name: "Wreckfest", isGame: true),
        "com.playdeadgames.inside": Known(name: "INSIDE", isGame: true), "com.agoodsnowman": Known(name: "A Good Snowman", isGame: true),
        "com.celeste": Known(name: "Celeste", isGame: true), "com.valve.hl2": Known(name: "Half-Life 2", isGame: true),
    ]
}

/// Zwykłe nazwy miejsc, w których programy trzymają pliki.
public enum Place {
    public static func name(_ path: String) -> String {
        for (part, name) in places where path.contains(part) { return name }
        return path.contains("/var/folders/") ? (path.contains("/T/") ? L("Pliki tymczasowe") : L("Pamięć podręczna")) : L("Inne pliki")
    }
    private static let places: [(String, String)] = [
        ("/Library/Application Support/", L("Dane programu")), ("/Library/Preferences/", L("Ustawienia")), ("/Library/Caches/", L("Pamięć podręczna")),
        ("/Library/Logs/", L("Dzienniki")), ("/Library/Saved Application State/", L("Układ okien")), ("/Library/Containers/", L("Dane programu (kontener)")),
        ("/Library/Group Containers/", L("Dane wspólne programów")), ("/Library/Application Scripts/", L("Folder na skrypty")),
        ("/Library/HTTPStorages/", L("Dane sieciowe i ciasteczka")), ("/Library/Cookies/", L("Ciasteczka")), ("/Library/WebKit/", L("Dane stron")),
        ("/Library/LaunchAgents/", L("Uruchamianie w tle")), ("/Library/LaunchDaemons/", L("Uruchamianie w tle")),
        ("/Library/PrivilegedHelperTools/", L("Narzędzie pomocnicze")), ("/Users/Shared/", L("Folder Udostępnione")),
    ]
}
