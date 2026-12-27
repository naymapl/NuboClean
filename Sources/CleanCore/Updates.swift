import Foundation

/// Porównywanie numerów wersji w różnych zapisach: „1.4.10”, „v2.0”, „3.7.11beta2”, „3.13.8,1192”.
public enum Version {
    private enum Part: Equatable { case number(Int), word(String) }
    private static let early: Set<String> = ["a", "alpha", "b", "beta", "rc", "pre", "preview", "dev", "nightly", "snapshot"]

    private static func parts(_ s: String) -> [Part] {
        // To, co po przecinku, myślniku lub spacji, to numer kompilacji albo opis.
        let main = s.lowercased().drop { !$0.isASCII || !$0.isNumber }.prefix { !",-+ (".contains($0) }
        var list: [Part] = [], word = "", number = ""
        func flush() {
            if let n = Int(number) { list.append(.number(n)) } else if !number.isEmpty { list.append(.number(.max)) }
            if !word.isEmpty { list.append(.word(word)) }
            word = ""; number = ""
        }
        for c in main {
            if c.isASCII, c.isNumber { if !word.isEmpty { flush() }; number.append(c) }
            else if c.isLetter { if !number.isEmpty { flush() }; word.append(c) }
            else { flush() }
        }
        flush()
        return list
    }

    /// „1.0b2” to wersja próbna, ale „1.36b” to poprawka do 1.36.
    private static func isEarly(_ w: String, _ list: [Part], _ i: Int) -> Bool { early.contains(w) && (w.count > 1 || i + 1 < list.count) }

    public static func isReadable(_ s: String) -> Bool { !parts(s).isEmpty }

    public static func isNewer(_ a: String, than b: String) -> Bool {
        let x = parts(a), y = parts(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : nil, r = i < y.count ? y[i] : nil
            if l == r { continue }
            switch (l, r) {
            case (.number(let m)?, .number(let n)?): return m > n
            case (.number(let m)?, nil): if m > 0 { return true }
            case (nil, .number(let n)?): if n > 0 { return false }
            case (.word(let w)?, .word(let v)?): return w > v
            case (.word(let w)?, nil): return !isEarly(w, x, i)
            case (nil, .word(let v)?): return isEarly(v, y, i)
            case (.number?, .word?): return true
            case (.word?, .number?): return false
            case (nil, nil): return false
            }
        }
        return false
    }
}

/// Najnowsza wersja znaleziona w sieci.
public struct Release: Codable, Sendable, Hashable {
    public enum Source: String, Codable, Sendable { case appStore, developer, homebrew, github }
    public var version: String
    /// Numer kompilacji; Sparkle porównuje właśnie jego.
    public var build: String?
    public var date: Date?
    public var size: Int64?
    public var source: Source
    public var download: URL?
    public var page: URL?
    /// Opis zmian od razu z odpowiedzi albo adres, pod którym leży.
    public var notes: String?
    public var notesURL: URL?
    public var storeID: Int?
    /// W katalogu zgadza się tylko nazwa programu, nie identyfikator.
    public var byName = false
    /// „autor/projekt” na GitHubie.
    public var repo: String?
    /// Suma kontrolna pliku podana przez GitHuba.
    public var sha256: String?

    init(version: String, source: Source) { self.version = version; self.source = source }
}

public struct AppUpdate: Identifiable, Hashable, Sendable {
    public enum State: Sendable, Hashable { case available, current, unknown(String) }
    public var id: String { path }
    public let path: String, name: String, version: String
    public let state: State
    public let release: Release?
    /// Po czym poznamy, że nowa wersja jest właściwa. Bez tego nie podmieniamy sami.
    public enum Proof: Sendable, Hashable {
        /// Stały podpis tego samego twórcy.
        case signature
        /// Program bez stałego podpisu: ten sam projekt na GitHubie i zgodna suma kontrolna.
        case checksum
        case none
    }
    public let proof: Proof
}

/// Sprawdza wersje u twórców programów, w App Store i w publicznym katalogu Homebrew. Niczego nie pobiera ani nie instaluje.
public struct Updates: Sendable {
    public typealias Fetch = @Sendable (URL, Int) async throws -> Data
    public struct Saved: Codable, Sendable {
        public var date: Date
        public var releases: [String: Release] = [:]
        /// Miały źródło, ale nie odpowiedziało.
        public var failed: Set<String> = []
        public init(date: Date) { self.date = date }
    }
    public struct Offline: Error {}

    let env: Env
    let fetch: Fetch
    let system: String

    public init(env: Env) {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        self.init(env: env, system: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)", fetch: env.isTest ? Self.files(env.root + "/siec") : Self.web)
    }
    init(env: Env, system: String, fetch: @escaping Fetch) { self.env = env; self.system = system; self.fetch = fetch }

    // MARK: Zapis

    private var file: String { env.data + "/aktualizacje.json" }
    public func saved() -> Saved? { FileManager.default.contents(atPath: file).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } }
    public func save(_ s: Saved) {
        try? FileManager.default.createDirectory(atPath: env.data, withIntermediateDirectories: true)
        try? JSONEncoder().encode(s).write(to: URL(fileURLWithPath: file), options: .atomic)
    }

    // MARK: Adresy podane przez użytkownika

    private var addressFile: String { env.data + "/adresy.json" }
    /// Po identyfikatorze, żeby adres przetrwał przeniesienie programu.
    private static func key(_ path: String) -> String { let id = Local(path).id; return id.isEmpty ? path : id.lowercased() }
    private func addressBook() -> [String: String] {
        let all = FileManager.default.contents(atPath: addressFile).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        return all.filter { GitHub.repo(from: $0.value) == $0.value }
    }
    public func addresses(_ apps: [AppInfo]) -> [String: String] {
        let book = addressBook()
        guard !book.isEmpty else { return [:] }
        return Dictionary(apps.compactMap { a in book[Self.key(a.path)].map { (a.path, $0) } }, uniquingKeysWith: { a, _ in a })
    }
    /// Zapisuje adres dopiero, gdy naprawdę są pod nim wydania. Bez adresu: zapomina.
    public func setAddress(_ path: String, _ repo: String?) async -> Bool {
        var book = addressBook(), saved = saved() ?? Saved(date: Date())
        if let repo {
            guard let d = try? await fetch(GitHub.latest(repo), 3_000_000), let r = GitHub.release(d, repo: repo) else { return false }
            book[Self.key(path)] = repo
            saved.releases[path] = r
            saved.failed.remove(path)
        } else {
            book[Self.key(path)] = nil
            saved.releases[path] = nil
        }
        try? FileManager.default.createDirectory(atPath: env.data, withIntermediateDirectories: true)
        try? JSONEncoder().encode(book).write(to: URL(fileURLWithPath: addressFile), options: .atomic)
        save(saved)
        return true
    }

    // MARK: Wynik

    /// Porównuje z tym, co jest na dysku teraz, więc świeżo zaktualizowany program sam znika z listy.
    public func compare(_ apps: [AppInfo], _ saved: Saved) -> [AppUpdate] {
        apps.filter { !$0.isHidden }.map { a in
            let l = Local(a.path), shown = l.short.isEmpty ? l.build : l.short
            func result(_ s: AppUpdate.State, _ r: Release? = nil) -> AppUpdate { AppUpdate(path: a.path, name: a.name, version: shown, state: s, release: r, proof: s == .available ? Installer.proof(a.path, r) : .none) }
            guard let r = saved.releases[a.path] else {
                if a.isApple, !l.isStore { return result(.unknown(L("Aktualizuje go macOS"))) }
                return result(.unknown(saved.failed.contains(a.path) ? L("Serwer z wersjami nie odpowiedział") : l.isStore ? L("App Store nie podaje jego wersji") : L("Nie podaje, gdzie szukać nowych wersji")))
            }
            return result(Self.isNewer(r, than: l) ? .available : .current, r)
        }
    }

    static func isStale(_ r: Release, _ l: Local) -> Bool {
        let mine = l.short.isEmpty ? l.build : l.short
        return Version.isNewer(mine, than: r.version) && !isNewer(r, than: l) && r.build != l.build
    }

    static func isNewer(_ r: Release, than l: Local) -> Bool {
        if let b = r.build, !l.build.isEmpty {
            if r.source == .developer { return Version.isNewer(b, than: l.build) }
            if b == l.build { return false }
        }
        // Wydania bywają oznaczone samym numerem kompilacji.
        if r.source == .github, !l.build.isEmpty, r.version == l.build { return false }
        return Version.isNewer(r.version, than: l.short.isEmpty ? l.build : l.short)
    }

    // MARK: Program na dysku

    struct Local {
        var id = "", short = "", build = "", isStore = false
        var feed: URL?, electron: URL?, github: String?
        init(_ path: String) {
            let d = NSDictionary(contentsOfFile: path + "/Contents/Info.plist") as? [String: Any] ?? [:]
            func text(_ k: String) -> String { (d[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            id = text("CFBundleIdentifier"); short = text("CFBundleShortVersionString"); build = text("CFBundleVersion")
            isStore = FS.exists(path + "/Contents/_MASReceipt/receipt")
            feed = Updates.secure(text("SUFeedURL"))
            guard let yml = FileManager.default.contents(atPath: path + "/Contents/Resources/app-update.yml").map({ String(decoding: $0, as: UTF8.self) }) else { return }
            let y = Updates.yaml(yml), channel = (y["channel"] ?? "latest") + "-mac.yml"
            if y["provider"] == "github", let o = y["owner"], let r = y["repo"], [o, r].allSatisfy(Updates.isPlain) {
                github = o + "/" + r
                electron = URL(string: "https://github.com/\(o)/\(r)/releases/latest/download/\(channel)")
            } else if y["provider"] == "generic", let u = y["url"].flatMap(Updates.secure) { electron = u.appendingPathComponent(channel) }
        }
    }

    static func isPlain(_ s: String) -> Bool { !s.isEmpty && s != ".." && s.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil }
    /// Tylko szyfrowane połączenia.
    static func secure(_ s: String) -> URL? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: t.lowercased().hasPrefix("http://") ? "https://" + t.dropFirst(7) : t), u.scheme?.lowercased() == "https", u.host?.isEmpty == false else { return nil }
        return u
    }
    static func yaml(_ s: String) -> [String: String] {
        var d: [String: String] = [:]
        for line in s.split(whereSeparator: \.isNewline) where line.first?.isLetter == true {
            guard let c = line.firstIndex(of: ":") else { continue }
            d[String(line[..<c])] = line[line.index(after: c)...].trimmingCharacters(in: CharacterSet(charactersIn: " '\""))
        }
        return d
    }

    // MARK: Sprawdzanie

    public func check(_ apps: [AppInfo]) async throws -> Saved {
        let list = apps.filter { !$0.isHidden }.map { ($0, Local($0.path)) }
        var out = Saved(date: Date()), answered = false, asked = false
        // Adres podany przez użytkownika ma pierwszeństwo przed wszystkim innym.
        let given = addresses(apps)
        // App Store: jedno pytanie o wszystkie naraz.
        let store = list.filter { $0.1.isStore && !$0.1.id.isEmpty }
        async let shop: [String: Release]? = store.isEmpty ? [:] : try? appStore(store.map(\.1.id))
        let own = await withTaskGroup(of: (String, Release?, Bool).self) { group in
            for (a, l) in list where !l.isStore && !a.isApple && given[a.path] == nil {
                guard l.feed != nil || l.electron != nil else { continue }
                group.addTask {
                    if let u = l.feed, let d = try? await fetch(u, 5_000_000) { return (a.path, Appcast.best(d, system: system), true) }
                    if let u = l.electron, let d = try? await fetch(u, 1_000_000) { return (a.path, Self.electron(d, base: u, github: l.github), true) }
                    return (a.path, nil, false)
                }
            }
            var r: [(String, Release?, Bool)] = []
            for await x in group { r.append(x) }
            return r
        }
        for (path, release, ok) in own { asked = true; if ok { answered = true }; if let release { out.releases[path] = release } else { out.failed.insert(path) } }
        if let found = await shop {
            if !store.isEmpty { asked = true; answered = true }
            for (a, l) in store { out.releases[a.path] = found[l.id.lowercased()] }
        } else { asked = true; store.forEach { out.failed.insert($0.0.path) } }

        // Reszta: katalog Homebrew. Pobieramy cały i szukamy u siebie, więc nikt nie dowiaduje się, jakie programy są na Macu.
        // Trafiają tu też programy z porzuconym kanałem, w którym najnowsza wersja jest starsza od zainstalowanej.
        let rest = list.filter { a, l in !l.isStore && !a.isApple && given[a.path] == nil && (out.releases[a.path].map { Self.isStale($0, l) } ?? true) }
        if !rest.isEmpty {
            asked = true
            if let d = try? await fetch(URL(string: "https://formulae.brew.sh/api/cask.json")!, 60_000_000), let casks = Casks(d) {
                answered = true
                let found = rest.compactMap { a, l in casks.find(FS.name(a.path), l.id, system: system).map { (a.path, $0) } }
                // Skrót albo starszy program o tej samej nazwie: pewne dopasowanie wygrywa z samą nazwą.
                let sure = Set(found.filter { !$0.1.byName }.compactMap(\.1.download))
                for (path, r) in found where !(r.byName && r.download.map(sure.contains) ?? false) { out.releases[path] = r; out.failed.remove(path) }
            } else { rest.forEach { if out.releases[$0.0.path] == nil { out.failed.insert($0.0.path) } } }
        }
        // Na końcu GitHub: adresy od użytkownika i te, które programy mają w środku.
        let left = list.filter { a, l in !l.isStore && !a.isApple && out.releases[a.path] == nil }.map(\.0.path)
        let hub = await withTaskGroup(of: (String, Release?)?.self) { group in
            for path in left {
                group.addTask {
                    guard let repo = given[path] ?? GitHub.embedded(in: path) else { return nil }
                    guard let d = try? await fetch(GitHub.latest(repo), 3_000_000) else { return (path, nil) }
                    return (path, GitHub.release(d, repo: repo))
                }
            }
            var r: [(String, Release?)] = []
            for await x in group { if let x { r.append(x) } }
            return r
        }
        for (path, release) in hub {
            asked = true
            if let release { answered = true; out.releases[path] = release; out.failed.remove(path) } else { out.failed.insert(path) }
        }
        if asked, !answered { throw Offline() }
        // Serwer milczy albo ma dość pytań (GitHub: 60 na godzinę): zostaje to, co wiemy z poprzedniego razu.
        if !out.failed.isEmpty, let before = saved() {
            for path in out.failed where out.releases[path] == nil {
                guard let r = before.releases[path], given[path] == nil || given[path] == r.repo else { continue }
                out.releases[path] = r
                out.failed.remove(path)
            }
        }
        return out
    }

    private func appStore(_ ids: [String]) async throws -> [String: Release] {
        var found: [String: Release] = [:]
        for start in stride(from: 0, to: ids.count, by: 50) {
            var c = URLComponents(string: "https://itunes.apple.com/lookup")!
            // „desktopSoftware” daje wersję na Maca. Bez tego programy wspólne z iPhone'em podają wersję z iPhone'a.
            c.queryItems = [URLQueryItem(name: "bundleId", value: ids[start..<min(start + 50, ids.count)].joined(separator: ",")),
                            URLQueryItem(name: "entity", value: "desktopSoftware"), URLQueryItem(name: "country", value: (Locale.current.region?.identifier ?? "US").lowercased())]
            found.merge(Self.store(try await fetch(c.url!, 5_000_000), system: system)) { a, _ in a }
        }
        return found
    }

    static func store(_ data: Data, system: String) -> [String: Release] {
        let results = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["results"] as? [[String: Any]] ?? []
        var found: [String: Release] = [:]
        for r in results {
            guard let id = r["bundleId"] as? String, let v = r["version"] as? String, let kind = r["kind"] as? String else { continue }
            // Przy programach wspólnych z iPhone'em wymagany system dotyczy iOS.
            if kind == "mac-software", let m = r["minimumOsVersion"] as? String, Version.isNewer(m, than: system) { continue }
            var x = Release(version: v, source: .appStore)
            x.date = (r["currentVersionReleaseDate"] as? String).flatMap(day)
            x.size = (r["fileSizeBytes"] as? String).flatMap(Int64.init)
            x.notes = r["releaseNotes"] as? String
            x.storeID = r["trackId"] as? Int
            found[id.lowercased()] = x
        }
        return found
    }

    static func electron(_ data: Data, base: URL, github: String?) -> Release? {
        let text = String(decoding: data, as: UTF8.self), y = yaml(text)
        guard let v = y["version"], Version.isReadable(v) else { return nil }
        var r = Release(version: v, source: .developer)
        r.date = y["releaseDate"].flatMap(day)
        // Lista plików: bierzemy ten na Apple silicon albo uniwersalny.
        var files: [(name: String, size: Int64?)] = []
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("- url:") { files.append((line.dropFirst(6).trimmingCharacters(in: CharacterSet(charactersIn: " '\"")), nil)) }
            else if line.hasPrefix("size:"), !files.isEmpty { files[files.count - 1].size = Int64(line.dropFirst(5).trimmingCharacters(in: .whitespaces)) }
        }
        if let f = files.first(where: { $0.name.contains("arm64") }) ?? files.first(where: { $0.name.contains("universal") }) ?? files.first {
            r.size = f.size
            r.download = URL(string: f.name, relativeTo: base).flatMap { secure($0.absoluteString) }
        }
        if let github {
            r.page = URL(string: "https://github.com/\(github)/releases/latest")
            r.notesURL = URL(string: "https://api.github.com/repos/\(github)/releases/latest")
        }
        return r
    }

    static func day(_ s: String) -> Date? {
        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        for p in ["EEE, d MMM yyyy HH:mm:ss Z", "EEE, d MMM yyyy HH:mm:ss zzz", "d MMM yyyy HH:mm:ss Z", "yyyy-MM-dd"] { f.dateFormat = p; if let d = f.date(from: s) { return d } }
        return nil
    }

    // MARK: Opis zmian

    /// Pobierany dopiero po wybraniu programu.
    public func notes(_ r: Release) async -> [NoteLine] {
        if let n = r.notes, !n.isEmpty { return Notes.read(n) }
        guard let u = r.notesURL, let d = try? await fetch(u, 3_000_000) else { return [] }
        if u.host == "api.github.com" { return Notes.read((try? JSONSerialization.jsonObject(with: d) as? [String: Any])?["body"] as? String ?? "") }
        return Notes.read(String(decoding: d, as: UTF8.self))
    }

    // MARK: Sieć

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 60
        c.httpShouldSetCookies = false
        c.httpAdditionalHeaders = ["User-Agent": "AppUpdateCheck/1.0"]
        return URLSession(configuration: c, delegate: OnlySecure(), delegateQueue: nil)
    }()
    private final class OnlySecure: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest n: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) {
            // Przekierowanie na http próbujemy przez https.
            guard let u = n.url.flatMap({ Updates.secure($0.absoluteString) }) else { return done(nil) }
            var q = n
            q.url = u
            done(q)
        }
    }
    static let web: Fetch = { url, limit in
        let (file, r) = try await session.download(from: url)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (r as? HTTPURLResponse)?.statusCode == 200, let n = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, n <= limit else { throw URLError(.badServerResponse) }
        return try Data(contentsOf: file)
    }
    /// Na próbę: odpowiedzi z folderu zamiast z sieci.
    static func files(_ folder: String) -> Fetch {
        { url, _ in
            let name = ((url.host ?? "") + url.path).replacingOccurrences(of: "/", with: "_")
            guard let d = FileManager.default.contents(atPath: folder + "/" + name) else { throw URLError(.cannotFindHost) }
            return d
        }
    }
}

/// Kanał aktualizacji Sparkle.
final class Appcast: NSObject, XMLParserDelegate {
    private struct Entry { var r = Release(version: "", source: .developer); var title = "", min = "", max = "", channel = "", os = "", notesLang = ""; var hasFile = false }
    private var items: [Entry] = [], now: Entry?, text = "", inDeltas = false, lang = ""

    static func best(_ data: Data, system: String) -> Release? {
        let a = Appcast(), p = XMLParser(data: data)
        p.delegate = a
        p.parse()
        let fit = a.items.filter { e in
            Version.isReadable(e.r.build ?? e.r.version) && e.channel.isEmpty && (e.os.isEmpty || e.os.lowercased().hasPrefix("mac"))
                && (e.min.isEmpty || !Version.isNewer(e.min, than: system)) && (e.max.isEmpty || !Version.isNewer(system, than: e.max))
        }.map(\.r)
        return fit.dropFirst().reduce(fit.first) { b, r in Version.isNewer(r.build ?? r.version, than: b!.build ?? b!.version) ? r : b }
    }

    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        text = ""
        lang = a["xml:lang"] ?? ""
        if e == "item" { now = Entry() }
        if e == "sparkle:deltas" { inDeltas = true }
        guard e == "enclosure", !inDeltas, now != nil, now?.hasFile == false else { return }
        if let os = a["sparkle:os"], !os.lowercased().hasPrefix("mac") { now?.os = os; return }
        now?.os = ""
        now?.hasFile = true
        now?.r.download = a["url"].flatMap(Updates.secure)
        now?.r.size = a["length"].flatMap(Int64.init).flatMap { $0 > 0 ? $0 : nil }
        if let v = a["sparkle:version"] { now?.r.build = v }
        if let v = a["sparkle:shortVersionString"] { now?.r.version = v }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) { text += s }
    func parser(_ p: XMLParser, foundCDATA d: Data) { text += String(decoding: d, as: UTF8.self) }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if e == "sparkle:deltas" { inDeltas = false }
        guard now != nil else { return }
        switch e {
        case "title": now?.title = t
        case "pubDate": now?.r.date = Updates.day(t)
        case "description": now?.r.notes = t.isEmpty ? nil : t
        case "link": now?.r.page = Updates.secure(t)
        case "sparkle:version": now?.r.build = t
        case "sparkle:shortVersionString": now?.r.version = t
        case "sparkle:minimumSystemVersion": now?.min = t
        case "sparkle:maximumSystemVersion": now?.max = t
        case "sparkle:channel": now?.channel = t
        case "sparkle:releaseNotesLink":
            // Bywa kilka języków: polski, potem angielski, potem pierwszy.
            func rank(_ l: String) -> Int { l.hasPrefix(isEnglish ? "en" : "pl") ? 3 : l.hasPrefix("en") ? 2 : 1 }
            if now?.r.notesURL == nil || rank(lang) > rank(now!.notesLang), let u = Updates.secure(t) { now?.r.notesURL = u; now?.notesLang = lang }
        case "item":
            if var x = now {
                if x.r.version.isEmpty { x.r.version = x.r.build ?? String(x.title.drop { !$0.isNumber }) }
                items.append(x)
            }
            now = nil
        default: break
        }
        text = ""
    }
}

/// Publiczny katalog programów Homebrew.
struct Casks {
    private var byApp: [String: [[String: Any]]] = [:]

    init?(_ data: Data) {
        guard let all = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        for c in all {
            for a in c["artifacts"] as? [[String: Any]] ?? [] {
                for v in a["app"] as? [Any] ?? [] {
                    guard let n = v as? String ?? (v as? [String: Any])?["target"] as? String else { continue }
                    byApp[FS.name(n).lowercased(), default: []].append(c)
                }
            }
        }
    }

    func find(_ app: String, _ id: String, system: String) -> Release? {
        var best: (score: Int, r: Release)?
        for c in byApp[app.lowercased()] ?? [] {
            guard let token = c["token"] as? String, let full = c["version"] as? String, Version.isReadable(full) else { continue }
            // „nazwa@beta” i „nazwa@nightly” to wydania próbne, „nazwa@7” to starsza linia.
            if let at = token.firstIndex(of: "@"), !token[token.index(after: at)...].allSatisfy({ $0.isNumber || $0 == "." }) { continue }
            if let need = ((c["depends_on"] as? [String: Any])?["macos"] as? [String: Any])?[">="] as? [String], let m = need.first, Version.isNewer(m, than: system) { continue }
            let known = !id.isEmpty && Self.strings(c["artifacts"] ?? []).contains { Self.mentions($0.lowercased(), id.lowercased()) }
            let score = (known ? 2 : 0) + (c["deprecated"] as? Bool == true ? 0 : 1)
            guard best.map({ score > $0.score }) ?? true else { continue }
            let bits = full.split(separator: ",", omittingEmptySubsequences: false)
            var r = Release(version: String(bits[0]), source: .homebrew)
            r.build = bits.count > 1 ? String(bits[1]) : nil
            r.byName = !known
            r.page = (c["homepage"] as? String).flatMap(Updates.secure)
            if let u = c["url"] as? String {
                r.download = Updates.secure(u)
                if let p = r.download?.pathComponents, r.download?.host == "github.com", p.count > 6, p[3] == "releases", p[4] == "download", [p[1], p[2], p[5]].allSatisfy(Updates.isPlain) {
                    r.notesURL = URL(string: "https://api.github.com/repos/\(p[1])/\(p[2])/releases/tags/\(p[5])")
                }
            }
            best = (score, r)
        }
        return best?.r
    }

    private static func strings(_ v: Any) -> [String] {
        if let s = v as? String { return [s] }
        if let l = v as? [Any] { return l.flatMap(strings) }
        return (v as? [String: Any])?.values.flatMap(strings) ?? []
    }
    /// Cały identyfikator, a nie jego początek.
    private static func mentions(_ s: String, _ id: String) -> Bool {
        guard let r = s.range(of: id) else { return false }
        func edge(_ c: Character?) -> Bool { c.map { !$0.isLetter && !$0.isNumber } ?? true }
        return edge(r.lowerBound == s.startIndex ? nil : s[s.index(before: r.lowerBound)]) && edge(r.upperBound == s.endIndex ? nil : s[r.upperBound])
    }
}

public struct NoteLine: Sendable, Hashable {
    public enum Style: Sendable { case heading, bullet, text }
    public let style: Style
    public let text: String
    public init(style: Style, text: String) { self.style = style; self.text = text }
}

/// Opisy zmian bywają w HTML-u, Markdownie albo zwykłym tekstem. Zostawiamy samą treść.
enum Notes {
    static let limit = 60

    static func read(_ s: String) -> [NoteLine] {
        let isHTML = s.range(of: "<(p|ul|li|h[1-6]|br|div|html|body|b|strong)\\b[^>]*>", options: [.regularExpression, .caseInsensitive]) != nil
        var out: [NoteLine] = []
        for l in isHTML ? html(s) : plain(s) where out.last != l { out.append(l) }
        while out.last?.style == .heading { out.removeLast() }
        guard out.count > limit else { return out }
        return Array(out.prefix(limit)) + [NoteLine(style: .text, text: "…")]
    }

    private static func plain(_ s: String) -> [NoteLine] {
        // Tekst łamany ręcznie co kilkadziesiąt znaków składamy z powrotem w zdania.
        var lines: [String] = [], last = 0
        for raw in s.replacingOccurrences(of: "\r\n", with: "\n").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let t = raw.trimmingCharacters(in: .whitespaces)
            let opens = t.first.map { "#-*•–=_".contains($0) } ?? true
            if !opens, (40...100).contains(last), let p = lines.last, let e = p.last, !".:!?".contains(e), !p.hasPrefix("#") { lines[lines.count - 1] += " " + t } else { lines.append(t) }
            last = t.count
        }
        return lines.compactMap { raw in
            var t = raw.trimmingCharacters(in: .whitespaces), style = NoteLine.Style.text
            if t.isEmpty || t.allSatisfy({ "-=*_".contains($0) }) { return nil }
            if t.hasPrefix("#") { style = .heading; t = String(t.drop { $0 == "#" }) }
            else if let f = t.first, "-*•–".contains(f), t.dropFirst().first == " " { style = .bullet; t = String(t.dropFirst()) }
            t = t.replacingOccurrences(of: "!?\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
                .replacingOccurrences(of: "\\*\\*|__|`", with: "", options: .regularExpression)
            return line(style, t)
        }
    }

    private static func html(_ s: String) -> [NoteLine] {
        var t = s
        for tag in ["head", "style", "script", "svg", "nav", "header", "footer", "noscript", "button"] {
            t = t.replacingOccurrences(of: "<\(tag)\\b[\\s\\S]*?</\(tag)\\s*>", with: " ", options: [.regularExpression, .caseInsensitive])
        }
        t = t.replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: " ", options: .regularExpression)
        var out: [NoteLine] = [], style = NoteLine.Style.text, buffer = ""
        func flush() { if let l = line(style, buffer) { out.append(l) }; buffer = "" }
        var rest = Substring(t)
        while let open = rest.firstIndex(of: "<") {
            buffer += rest[..<open]
            guard let close = rest[open...].firstIndex(of: ">") else { rest = ""; break }
            let tag = rest[rest.index(after: open)..<close].lowercased(), ends = tag.hasPrefix("/")
            let name = tag.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }
            rest = rest[rest.index(after: close)...]
            switch name {
            case "h1", "h2", "h3", "h4", "h5", "h6": flush(); style = ends ? .text : .heading
            case "li": flush(); style = ends ? .text : .bullet
            case "p", "div", "br", "ul", "ol", "tr", "section", "article", "body", "html", "table", "dt", "dd", "hr", "pre", "blockquote":
                let inItem = style == .bullet && !buffer.contains { !$0.isWhitespace }
                flush()
                if !inItem, name != "br" { style = .text }
            default: break
            }
        }
        buffer += rest
        flush()
        return out
    }

    private static func line(_ style: NoteLine.Style, _ s: String) -> NoteLine? {
        let t = entities(s).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.isEmpty ? nil : NoteLine(style: style, text: String(t.prefix(600)))
    }

    private static func entities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        var t = s
        for (k, v) in ["nbsp": " ", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "ndash": "–", "mdash": "—", "hellip": "…", "rsquo": "’", "lsquo": "‘", "ldquo": "“", "rdquo": "”", "bull": "•", "copy": "©"] {
            t = t.replacingOccurrences(of: "&\(k);", with: v)
        }
        while let r = t.range(of: "&#(x[0-9A-Fa-f]{1,6}|[0-9]{1,7});", options: .regularExpression) {
            let code = t[r].dropFirst(2).dropLast(), n = code.first == "x" ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
            t.replaceSubrange(r, with: n.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? "")
        }
        return t.replacingOccurrences(of: "&amp;", with: "&")
    }
}
