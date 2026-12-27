import Foundation

/// Ostatnie słowo w sprawie usuwania. Pytany przy skanowaniu i drugi raz tuż przed usunięciem.
///
/// Zasada: wolno tylko to, co wprost dozwolone dla danego rodzaju znaleziska, i nigdy nic,
/// co leży w chronionym folderze, zawiera go albo prowadzi przez dowiązanie symboliczne.
public struct Guardian: Sendable {
    public enum Verdict: Equatable, Sendable {
        case allowed
        case blocked(String)
    }

    let env: Env
    private let protected: [(path: String, why: String)]
    /// Zapisy gier: chronione, ale przy odinstalowaniu gry można je świadomie zaznaczyć.
    private let saves: [String]

    public init(env: Env) {
        self.env = env
        let system = L("Część systemu macOS")
        let personal = L("Twoje dokumenty i dane osobiste")
        let secrets = L("Hasła i klucze")
        let chats = L("Dane komunikatora. Usuń je w samej aplikacji")
        var list: [(String, String)] = []
        // Przed „/usr”, bo liczy się pierwszy powód.
        list.append((env.system("/usr/local"), L("Usuwa się je tak, jak zostały zainstalowane, w Terminalu")))
        list.append((env.system("/opt/homebrew"), L("Pakiety usuwa się poleceniem brew uninstall")))
        for p in ["/System", "/bin", "/sbin", "/usr", "/private/etc", "/private/var/db", "/private/var/root", "/Library/Apple",
                  "/Library/Keychains", "/Library/SystemExtensions", "/Library/Frameworks", "/Library/Developer/CommandLineTools",
                  "/Applications/Utilities"] {
            list.append((env.system(p), system))
        }
        for p in ["Documents", "Desktop", "Pictures", "Movies", "Music", "Public"] { list.append((env.home + "/" + p, personal)) }
        for p in [".ssh", ".gnupg", ".aws", ".kube", ".config", ".claude", ".local", ".password-store", ".docker"] {
            list.append((env.home + "/" + p, secrets))
        }
        for p in ["Mail", "Messages", "Safari", "Calendars", "Reminders", "Accounts", "Photos", "Mobile Documents", "CloudStorage",
                  "Contacts", "Notes", "Biome", "IdentityServices", "Suggestions", "Passes", "Cookies", "Health", "Metadata",
                  "Application Support/AddressBook", "Application Support/MobileSync", "Application Support/CloudDocs",
                  "Application Support/CallHistoryDB", "Application Support/Knowledge", "Application Support/FileProvider"] {
            list.append((env.library + "/" + p, personal))
        }
        list.append((env.library + "/Keychains", secrets))
        for p in ["Signal", "Telegram Desktop", "WhatsApp", "discord", "Slack", "Element", "Session", "Threema", "ViberPC",
                  "Skype", "Wire", "Keybase", "Microsoft/Teams", "Microsoft Teams", "Messenger", "Beeper", "zoom.us"] {
            list.append((env.library + "/Application Support/" + p, chats))
        }
        saves = [FS.key(env.library + "/Application Support/pgr4/user")]
        list.append((env.library + "/Application Support/pgr4/user", L("Zapisy gry")))
        list.append((env.data, L("Dziennik NuboClean")))
        protected = list.map { (FS.key($0.0), $0.1) }
    }

    /// Fragmenty nazw, po których poznajemy dane komunikatorów i menedżerów haseł,
    /// niezależnie od tego, w którym folderze Biblioteki leżą.
    private static let chatTokens = ["whispersystems", "signal-desktop", "whatsapp", "whatrust", "telegram", "tdesktop", "hnc.discord",
                                     "slackmacgap", "com.viber", "com.skype", "ch.threema", "im.riot", "keybase", "facebook.archon",
                                     "microsoft.teams", "oxen.session", "com.wire", "beeper"]
    private static let secretTokens = ["agilebits", "1password", "bitwarden", "enpass", "keepassxc", "strongbox", "lastpass", "dashlane",
                                       "ledger live", "exodus", "electrum", "protonpass", "authy"]

    /// Składniki pamięci podręcznej silnika Chromium, z którego korzysta wiele programów.
    static let chromiumCaches: Set<String> = ["cache", "code cache", "gpucache", "dawncache", "dawngraphitecache", "dawnwebgpucache",
                                              "grshadercache", "shadercache", "graphitedawncache", "gpupersistentcache",
                                              "component_crx_cache", "extensions_crx_cache"]

    /// Pliki, które strony odłożyły sobie do szybszego otwierania i pracy bez internetu.
    /// Obok leżą „Database” i „ScriptCache”: rejestr powiadomień i aplikacji internetowych. Te zostają.
    /// Zwraca folder profilu dla „Service Worker/CacheStorage” i „WebStorage/<numer>/CacheStorage”.
    static func offlinePagesProfile(_ path: String) -> String? {
        guard FS.name(path) == "CacheStorage" else { return nil }
        let holder = FS.parent(path), above = FS.parent(holder), number = FS.name(holder)
        if number == "Service Worker" { return above }
        return FS.name(above) == "WebStorage" && !number.isEmpty && number.allSatisfy(\.isNumber) ? FS.parent(above) : nil
    }

    static func isApple(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.hasPrefix("com.apple.") || n.contains(".com.apple.") || n == "com.apple" || n.hasPrefix("org.cups.") || n.hasPrefix("apple") || n.hasPrefix(".globalpreferences")
    }

    public func warning(_ path: String) -> String? { saves.contains(FS.key(path)) ? L("Zapisy gry. Po usunięciu zaczniesz ją od nowa") : nil }
    /// Folder gry, w którym obok jej plików leżą zapisy. Pokazujemy jego zawartość osobno.
    func holdsSaves(_ folder: String) -> Bool { let k = FS.key(folder); return saves.contains { FS.parent($0) == k && FS.exists($0) } }

    public func check(_ path: String, _ kind: Kind) -> Verdict {
        // 1. Ścieżka ma być dosłowna: bez „..”, bez dowiązań po drodze.
        guard path.hasPrefix("/"), !path.contains("//"), !path.contains("/../"), !path.contains("/./"),
              !path.hasSuffix("/"), !path.hasSuffix("/.."), !path.hasSuffix("/."), !path.contains("\0") else { return .blocked(L("Nieprawidłowa ścieżka")) }
        if env.isTest, !FS.isInside(path, env.root) { return .blocked(L("Poza folderem testowym")) }
        guard let real = FS.real(FS.parent(path)), FS.key(real) == FS.key(FS.parent(path)) else {
            return .blocked(L("Prowadzi przez dowiązanie do innego miejsca"))
        }
        if let info = FS.info(path), info.isLink { return .blocked(L("To dowiązanie, a nie plik")) }

        // 2. Miejsca nietykalne: one same, ich zawartość i wszystko, co je zawiera.
        let key = FS.key(path)
        let receipt = kind == .appFile && Self.isReceipt(path, env)
        for p in protected {
            if kind == .appFile, key == p.path, saves.contains(key) { continue }
            if receipt, p.path == FS.key(env.system("/private/var/db")) { continue }
            if key == p.path || key.hasPrefix(p.path + "/") { return .blocked(p.why) }
            if p.path.hasPrefix(key + "/"), FS.exists(p.path) { return .blocked(L("Zawiera chronione dane: \(FS.name(p.path))")) }
        }
        if let why = sensitive(path, kind) { return .blocked(why) }

        // 3. Każdy rodzaj ma swoje dozwolone miejsca.
        guard allowed(path, kind) else { return .blocked(L("Poza miejscami, w których NuboClean może usuwać")) }
        if FS.isLocked(path) { return .blocked(L("Zablokowane przez macOS")) }
        if FS.containsMount(path) { return .blocked(L("W środku jest podłączony dysk")) }
        return .allowed
    }

    private func sensitive(_ path: String, _ kind: Kind) -> String? {
        // Pamięć podręczna, dzienniki i pliki tymczasowe nie zawierają rozmów ani haseł.
        let volatile: [String] = [env.library + "/Caches", env.library + "/Logs", env.temp, env.cache]
        if kind == .app || volatile.contains(where: { FS.isInside(path, $0) }) { return nil }
        guard FS.isInside(path, env.library) || FS.isInside(path, env.system("/Library")) || FS.isInside(path, env.system("/Users/Shared")) else { return nil }
        let key = FS.key(path)
        if Self.chatTokens.contains(where: key.contains) { return L("Dane komunikatora. Usuń je w samej aplikacji") }
        if Self.secretTokens.contains(where: key.contains) { return L("Dane menedżera haseł. Usuń je w samej aplikacji") }
        return nil
    }

    private func allowed(_ path: String, _ kind: Kind) -> Bool {
        let up = FS.key(FS.parent(path)), name = FS.name(path), lower = name.lowercased(), lib = env.library
        func directly(in folders: [String]) -> Bool { folders.contains { FS.key($0) == up } }

        switch kind {
        case .cache:
            return directly(in: [lib + "/Caches", env.cache]) && !Self.isApple(name) && !Self.systemCaches.contains(lower)
        case .systemCache:
            return directly(in: [env.system("/Library/Caches"), env.system("/Library/Logs")]) && !Self.isApple(name) && !Self.systemNames.contains(lower)
        case .containerCache:
            let parts = path.dropFirst(lib.count).split(separator: "/").map(String.init)
            return FS.isInside(path, lib + "/Containers") && parts.count == 5 && parts[2...] == ["Data", "Library", "Caches"] && !Self.isApple(parts[1])
        case .appCache:
            guard FS.isInside(FS.parent(path), lib + "/Application Support") else { return false }
            if let profile = Self.offlinePagesProfile(path) { return Self.looksLikeChromium(profile) }
            guard Self.chromiumCaches.contains(lower) else { return false }
            return Self.looksLikeChromium(FS.parent(path))
        case .devCache:
            return Self.devCaches(env).contains { FS.key($0.path) == FS.key(path) } || directly(in: [env.home + "/.cache"])
        case .log:
            return directly(in: [lib + "/Logs"]) && !Self.isApple(name) && !Self.systemNames.contains(lower)
        case .temp:
            return directly(in: [env.temp]) && !Self.isApple(name) && !Self.systemTemp.contains(lower)
        case .installer:
            guard FS.info(path)?.isFile == true else { return false }
            let ext = (lower as NSString).pathExtension
            if directly(in: [env.home + "/Downloads"]) { return ["dmg", "pkg", "mpkg", "xip"].contains(ext) }
            return ext == "ipsw" && directly(in: [lib + "/iTunes/iPhone Software Updates", lib + "/iTunes/iPad Software Updates"])
        case .build:
            if directly(in: [lib + "/Developer/Xcode/DerivedData"]) { return true }
            guard FS.isInside(path, env.home), !FS.isInside(path, lib) else { return false }
            return !path.dropFirst(env.home.count + 1).hasPrefix(".") && Self.isBuildFolder(path)
        case .relocated:
            return directly(in: [env.system("/Users/Shared")]) && Self.isRelocated(name)
        case .packageManager:
            return FS.key(path) == FS.key(env.system("/opt/local"))
        case .app:
            guard lower.hasSuffix(".app"), !Self.isApple((lower as NSString).deletingPathExtension + "."), name != "NuboClean.app" else { return false }
            // Nie program ukryty wewnątrz innego programu.
            guard !FS.parent(path).lowercased().contains(".app/") && !FS.parent(path).lowercased().hasSuffix(".app") else { return false }
            return [env.system("/Applications"), env.home + "/Applications", lib + "/Application Support"].contains { FS.isInside(path, $0) }
        case .hidden:
            return directly(in: [env.home]) && name.hasPrefix(".") && FS.isDirectory(path) && !Self.shellFolders.contains(lower)
        case .bigFile:
            // Tylko zwykły plik użytkownika: nie z Biblioteki, nie z ukrytego folderu i nie ze środka paczki.
            guard let info = FS.info(path), info.isFile, info.flags & FS.dataless == 0, FS.isInside(path, env.home),
                  !FS.isInside(path, lib), !FS.isInside(path, env.home + "/Applications") else { return false }
            var folder = env.home
            for part in path.dropFirst(env.home.count + 1).split(separator: "/").map(String.init) {
                if part.hasPrefix(".") || folder != env.home && FS.isPackage(folder) { return false }
                folder += "/" + part
            }
            return true
        case .appFile, .leftover:
            if holdsSaves(FS.parent(path)), Self.vendorRoots(env).contains(where: { FS.key($0) == FS.key(FS.parent(FS.parent(path))) }) { return true }
            if kind == .appFile {
                if Names.webKitClient(name) != nil { return directly(in: [env.temp, env.cache]) }
                if Self.isOptionalApple(name) { return directly(in: Self.dataRoots(env).filter { !$0.hasSuffix("/LaunchDaemons") && !$0.hasSuffix("/PrivilegedHelperTools") }) }
                if directly(in: [lib + "/Developer"]) { return Self.xcodeFolders[name] != nil }
                if Self.isReceipt(path, env) { return true }
            }
            guard !Self.isApple(name), !Self.systemNames.contains(lower) else { return false }
            if directly(in: Self.dataRoots(env)) { return true }
            // Drugi poziom: folder programu wewnątrz folderu producenta.
            let vendor = FS.parent(path), roots = Self.vendorRoots(env)
            return roots.contains { FS.key($0) == FS.key(FS.parent(vendor)) } && !Self.isApple(FS.name(vendor)) && !Self.systemNames.contains(FS.name(vendor).lowercased())
        }
    }

    // MARK: - Programy Apple, które instaluje się samemu

    /// Reszta „com.apple” to macOS i pozostaje nietykalna.
    private static let optionalApple = ["com.apple.dt", "com.apple.iwork", "com.apple.keynote", "com.apple.pages", "com.apple.numbers", "com.apple.garageband", "com.apple.garageband10",
                                        "com.apple.imovieapp", "com.apple.finalcut", "com.apple.finalcuttrial", "com.apple.logic10", "com.apple.motionapp", "com.apple.compressor",
                                        "com.apple.mainstage3", "com.apple.testflight", "com.apple.configurator.ui", "com.apple.playgrounds"]
    static func isOptionalApple(_ name: String) -> Bool {
        let id = Names.owner(name).id
        return optionalApple.contains { id == $0 || id.hasPrefix($0 + ".") }
    }

    /// Foldery Xcode'a w ~/Library/Developer; opis mają te, w których może być coś cennego.
    static let xcodeFolders: [String: String] = ["Xcode": L("Ustawienia, archiwa i profile Xcode'a"), "CoreSimulator": L("Symulatory razem z danymi w nich"), "CoreDevice": "",
                                                 "DVTDownloads": "", "DeveloperDiskImages": "", "XCTestDevices": ""]

    static func receipts(_ env: Env) -> String { env.system("/private/var/db/receipts") }
    /// Spis plików, który zostawia po sobie instalator .pkg.
    static func isReceipt(_ path: String, _ env: Env) -> Bool {
        let name = FS.name(path)
        return FS.key(FS.parent(path)) == FS.key(receipts(env)) && ["plist", "bom"].contains((name as NSString).pathExtension) && !isApple(name) && FS.info(path)?.isFile == true
    }

    // MARK: - Miejsca

    /// Foldery, w których programy zostawiają swoje dane.
    static func dataRoots(_ env: Env) -> [String] {
        let l = env.library
        return ["Application Support", "Caches", "Containers", "Group Containers", "Application Scripts", "HTTPStorages", "WebKit",
                "Logs", "Preferences", "Preferences/ByHost", "Saved Application State", "LaunchAgents", "Internet Plug-Ins",
                "PreferencePanes", "QuickLook", "Services", "Input Methods", "Screen Savers", "ColorPickers",
                "Logs/DiagnosticReports", "Application Support/CrashReporter"].map { l + "/" + $0 }
            + ["Application Support", "Caches", "Logs", "Preferences", "LaunchAgents", "LaunchDaemons", "PrivilegedHelperTools",
               "Extensions", "Internet Plug-Ins", "PreferencePanes"].map { env.system("/Library/") + $0 }
            + [env.system("/Users/Shared"), env.system("/Users/Shared/Library/Application Support"), env.temp, env.cache]
    }

    static func vendorRoots(_ env: Env) -> [String] {
        [env.library + "/Application Support", env.library + "/Logs", env.library + "/Caches", env.system("/Library/Application Support"),
         env.system("/Users/Shared")]
    }

    static func devCaches(_ env: Env) -> [(path: String, title: String, note: String)] {
        let h = env.home
        return [
            (h + "/.npm/_cacache", "npm", L("Pobrane pakiety; npm ściągnie je ponownie")),
            (h + "/.bun/install/cache", "Bun", L("Pobrane pakiety")),
            (h + "/.gradle/caches", "Gradle", L("Pobrane biblioteki; pierwsze budowanie potrwa dłużej")),
            (h + "/.cargo/registry/cache", "Cargo (Rust)", L("Pobrane paczki")),
            (h + "/.node-gyp", "node-gyp", L("Pobrane nagłówki Node.js")),
            (h + "/Library/Developer/Xcode/iOS DeviceSupport", L("Xcode: symbole iOS"), L("Odtworzą się po podłączeniu telefonu")),
            (h + "/Library/Developer/CoreSimulator/Caches", L("Symulator iOS"), L("Pamięć podręczna symulatora")),
        ]
    }

    static func looksLikeChromium(_ folder: String) -> Bool {
        ["Code Cache", "GPUCache", "Local State", "Network Persistent State"].contains { FS.exists(folder + "/" + $0) }
    }

    static func isRelocated(_ name: String) -> Bool {
        name.range(of: #"^(Previously )?Relocated Items( \d+)?$"#, options: .regularExpression) != nil
    }

    /// Folder po budowaniu musi mieć obok plik projektu, z którego da się go odtworzyć.
    static func isBuildFolder(_ path: String) -> Bool {
        guard FS.isDirectory(path) else { return false }
        let up = FS.parent(path)
        func beside(_ names: String...) -> Bool { names.contains { FS.exists(up + "/" + $0) } }
        switch FS.name(path) {
        case "node_modules": return beside("package.json")
        case "target": return beside("Cargo.toml") && FS.exists(path + "/CACHEDIR.TAG")
        case ".build": return beside("Package.swift")
        case "Pods": return beside("Podfile")
        case ".gradle": return beside("build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts")
        case ".next", ".nuxt": return beside("package.json")
        case "__pycache__": return true
        case "build", "cmake-build-debug", "cmake-build-release": return FS.exists(path + "/CMakeCache.txt")
        default: return false
        }
    }

    /// Bez nich Terminal, kosz albo drukarki przestałyby działać jak dotąd.
    static let shellFolders: Set<String> = [".trash", ".cache", ".config", ".local", ".oh-my-zsh", ".zsh_sessions", ".cups", ".ssh", ".gnupg", ".vim", ".emacs.d"]

    static let systemCaches: Set<String> = ["cloudkit", "gamekit", "geoservices", "familycircled", "familycircle", "passkit", "askpermissiond", "icloudmailagent"]
    static let systemTemp: Set<String> = ["temporaryitems", ".addressbooklocks", ".links", "audiocomponentregistrar", "apptranslocation"]
    /// Foldery samego macOS, które nie zaczynają się od „com.apple”.
    static let systemNames: Set<String> = [
        "addressbook", "animoji", "app store", "askpermission", "audio", "baseband", "btserver", "callhistorydb", "callhistorytransactions",
        "categories", "clouddocs", "cloudkit", "colorsync", "contactsd", "controlcenter", "coresimulator", "crashreporter", "db",
        "default.store", "default.store-shm", "default.store-wal", "desktop pictures", "diagnosticreports", "differentialprivacy",
        "directoryservice", "discrecording.log", "diskimages", "dock", "edgeagent", "facetime", "fileprovider", "fsck_hfs.log", "homeenergyd",
        "icdd", "icloud", "icloudmailagent", "identityservicesd", "ilifemediabrowser", "intelligenceflow", "knowledge", "launchagents",
        "livefsd", "locationaccessstored", "logging", "mobilesync", "networkserviceproxy", "opendirectory", "photossearch.aapbz",
        "photosupgrade.aapbz", "privacypreservingmeasurement", "privatecloudcomputed", "proapps", "sc info", "script editor", "siri",
        "sirittsservice", "stickersd", "summary-events", "syncservices", "systemconfiguration", "tipsd", "videosubscriptionsd",
        "windowserver", "xsan", "library", "caches", "databases", "webpush", "appplaceholdersyncd", "assistant", "localprofile",
        "motion", "preferences", "byhost", "logs", "hidfw-crashlogs", "trustd", "diagnostics", "temporaryitems",
        "temporarydirectory", "lkdc-setup.log", "mcxtools.log", ".tipkit", ".metadata_never_index", "homebrew", "printers",
    ]
}
