import Foundation

/// Pakiet Homebrew, na który czeka nowsza wersja.
public struct BrewPackage: Codable, Hashable, Sendable, Identifiable {
    public let name: String, isCask: Bool, installed: String, latest: String
    public var isPinned = false
    public var about: String?, page: URL?
    /// Zainstalowany na życzenie, a nie dociągnięty przez inny pakiet.
    public var isRequested = true
    public var neededBy: [String] = []
    /// Programy z oknem, które ten pakiet instaluje.
    public var apps: [String] = []
    public var id: String { "brew:\(isCask ? "cask" : "formula"):\(name)" }
    public var title: String { FS.name(name) }
    public var command: String { "brew upgrade \(isCask ? "--cask" : "--formula") \(name)" }
}

/// Rozmawia z zainstalowanym Homebrew. Pobieranie, sprawdzanie sum kontrolnych i podmianę robi sam Homebrew.
public struct Homebrew: Sendable {
    public struct Saved: Codable, Sendable, Equatable {
        public var date: Date, count: Int, packages: [BrewPackage]
    }
    public enum Step: Sendable { case downloading, installing }

    let env: Env, prefix: String
    private var tool: String { prefix + "/bin/brew" }
    private var file: String { env.data + "/homebrew.json" }
    public var log: String { env.data + "/homebrew.log" }

    /// Nic, gdy Homebrew nie jest zainstalowany.
    public init?(env: Env) {
        guard let p = ["/opt/homebrew", "/usr/local"].map(env.system).first(where: { access($0 + "/bin/brew", X_OK) == 0 }) else { return nil }
        self.env = env
        prefix = p
    }

    // MARK: Sprawdzanie

    /// `brew update`, a potem lista. Bez sieci porównuje z ostatnim znanym katalogiem.
    /// `refresh: false` tylko czyta i niczego nie zapisuje.
    public func check(refresh: Bool = true) async throws -> Saved {
        let fresh = refresh ? try await run(["update", "--quiet"], limit: 180) : (0, Data(), "")
        let outdated = try await run(["outdated", "--json=v2"], limit: 90), info = try await run(["info", "--json=v2", "--installed"], limit: 90)
        guard outdated.code == 0, info.code == 0, let s = Self.read(outdated.out, info.out) else { throw Installer.Failure(L("Homebrew nie odpowiedział. \(Self.reason(outdated.code != 0 ? outdated.err : info.err))")) }
        // Stary katalog mógłby udawać, że wszystko jest aktualne.
        guard refresh else { return s }
        guard fresh.0 == 0 else { throw Installer.Failure(L("Homebrew nie mógł pobrać listy nowych wersji. \(Self.reason(fresh.2))")) }
        try? FileManager.default.createDirectory(atPath: env.data, withIntermediateDirectories: true)
        try? JSONEncoder().encode(s).write(to: URL(fileURLWithPath: file), options: .atomic)
        return s
    }

    /// Ostatni wynik bez tego, co od tamtej pory zaktualizowano albo odinstalowano. Nie uruchamia Homebrew.
    public func saved() -> Saved? {
        guard var s = FileManager.default.contents(atPath: file).flatMap({ try? JSONDecoder().decode(Saved.self, from: $0) }) else { return nil }
        s.packages.removeAll { !FS.exists(folder($0)) || isCurrent($0) || isGone($0) }
        return s
    }

    private func folder(_ p: BrewPackage) -> String { prefix + (p.isCask ? "/Caskroom/" : "/Cellar/") + p.title }
    func isCurrent(_ p: BrewPackage) -> Bool { FS.exists(folder(p) + "/" + p.latest) }

    /// Program wyrzucony ręcznie zostaje na liście Homebrew. Aktualizacja zainstalowałaby go z powrotem.
    private func isGone(_ p: BrewPackage) -> Bool {
        !p.apps.isEmpty && !p.apps.contains { a in
            [env.system("/Applications/"), env.home + "/Applications/", folder(p) + "/" + p.installed + "/"].contains { FileManager.default.fileExists(atPath: $0 + a) }
        }
    }

    static func isName(_ s: String) -> Bool { s.range(of: "^[A-Za-z0-9][A-Za-z0-9@._+/-]*$", options: .regularExpression) != nil && !s.contains("..") }
    private static func isVersion(_ s: String) -> Bool { !s.isEmpty && !s.contains("/") && !s.hasPrefix(".") }

    static func read(_ outdated: Data, _ info: Data) -> Saved? {
        func json(_ d: Data) -> [String: Any]? { try? JSONSerialization.jsonObject(with: d) as? [String: Any] }
        guard let new = json(outdated), let all = json(info), let formulae = all["formulae"] as? [[String: Any]], let casks = all["casks"] as? [[String: Any]] else { return nil }
        var users: [String: [String]] = [:]
        for f in formulae {
            guard let n = f["name"] as? String, let i = (f["installed"] as? [[String: Any]])?.last else { continue }
            for d in i["runtime_dependencies"] as? [[String: Any]] ?? [] { if let t = d["full_name"] as? String { users[FS.name(t), default: []].append(n) } }
        }
        var out: [BrewPackage] = []
        for (key, isCask) in [("formulae", false), ("casks", true)] {
            for o in new[key] as? [[String: Any]] ?? [] {
                guard let n = o["name"] as? String, isName(n), let v = o["current_version"] as? String, isVersion(v) else { continue }
                let old = (o["installed_versions"] as? [String])?.last ?? o["installed_versions"] as? String ?? ""
                var p = BrewPackage(name: n, isCask: isCask, installed: old, latest: v)
                p.isPinned = o["pinned"] as? Bool ?? false
                if let d = (isCask ? casks : formulae).first(where: { ($0[isCask ? "token" : "name"] as? String) == p.title }) {
                    p.about = d["desc"] as? String
                    p.page = (d["homepage"] as? String).flatMap(Updates.secure)
                    if isCask {
                        p.apps = (d["artifacts"] as? [[String: Any]] ?? []).flatMap { $0["app"] as? [Any] ?? [] }.compactMap { $0 as? String ?? ($0 as? [String: Any])?["target"] as? String }.map(FS.name)
                    } else {
                        p.isRequested = (d["installed"] as? [[String: Any]])?.last?["installed_on_request"] as? Bool ?? true
                        p.neededBy = Set(users[p.title] ?? []).sorted()
                    }
                }
                out.append(p)
            }
        }
        // Najpierw to, co ktoś sam zainstalował.
        out.sort { ($0.isRequested ? 0 : 1, $0.title) < ($1.isRequested ? 0 : 1, $1.title) }
        return Saved(date: Date(), count: formulae.count + casks.count, packages: out)
    }

    // MARK: Aktualizowanie

    /// `quit` zamyka program z oknem. Wywoływane po pobraniu, tuż przed podmianą.
    public func upgrade(_ p: BrewPackage, quit: @Sendable () async -> Bool = { true }, progress: @escaping @Sendable (Step) -> Void) async throws {
        guard Self.isName(p.name), !p.isPinned else { throw Installer.Failure(L("Tego pakietu nie da się zaktualizować.")) }
        if isCurrent(p) { return }   // zaktualizował się razem z innym
        guard !isGone(p) else { throw Installer.Failure(L("Tego programu nie ma już na dysku.")) }
        progress(.downloading)
        let kind = p.isCask ? "--cask" : "--formula"
        if p.isCask {
            let r = try await run(["fetch", kind, p.name], limit: 3600, log: true)
            guard r.code == 0 else { throw Installer.Failure(Self.explain(r.err)) }
            guard await quit() else { throw Installer.Failure(L("Program nie dał się zamknąć. Zamknij go i spróbuj ponownie.")) }
            progress(.installing)
        }
        let r = try await run(["upgrade", kind, p.name], limit: 7200, log: true) { if Self.isInstalling($0) { progress(.installing) } }
        guard r.code == 0 else { throw Installer.Failure(Self.explain(r.err)) }
        guard isCurrent(p) else { throw Installer.Failure(L("Homebrew skończył, ale nie ma wersji \(p.latest). Odśwież listę.")) }
    }

    /// Od tej chwili nie przerywamy.
    static func isInstalling(_ line: String) -> Bool {
        line.range(of: "^==> (Pouring|Installing|Purging|Backing|Moving|Unlinking|Linking|Running|Upgrading [^0-9])", options: .regularExpression) != nil
    }

    private static func reason(_ err: String) -> String {
        let lines = err.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        return String((lines.last { $0.hasPrefix("Error:") }.map { String($0.dropFirst(6)).trimmingCharacters(in: .whitespaces) } ?? lines.last { !$0.isEmpty } ?? "").prefix(300))
    }
    static func explain(_ err: String) -> String {
        let t = err.lowercased()
        if t.contains("sudo") { return L("Ten pakiet wymaga hasła administratora. Zaktualizuj go w Terminalu.") }
        if t.contains("already locked") || t.contains("another active homebrew") || t.contains("already running") { return L("Homebrew jest teraz zajęty w innym oknie. Spróbuj, gdy skończy.") }
        if t.contains("could not resolve host") || t.contains("failed to connect") { return L("Brak połączenia z internetem.") }
        if t.contains("mismatch") && (t.contains("sha") || t.contains("checksum")) { return L("Pobrany plik ma inną sumę kontrolną niż w katalogu Homebrew. Nic nie zostało zmienione.") }
        let r = reason(err)
        return r.isEmpty ? L("Homebrew zgłosił błąd.") : L("Homebrew zgłosił błąd: \(r)")
    }

    // MARK: Uruchamianie

    /// Wyjście idzie do plików, więc zamknięcie NuboClean nie przerywa Homebrew w połowie instalacji.
    private func run(_ arguments: [String], limit: TimeInterval, log keeps: Bool = false, line: ((String) -> Void)? = nil) async throws -> (code: Int32, out: Data, err: String) {
        try Task.checkCancellation()
        let fm = FileManager.default, folder = NSTemporaryDirectory() + "NuboClean-brew-" + UUID().uuidString
        try fm.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(atPath: folder) }
        let out = folder + "/out", err = folder + "/err"
        guard fm.createFile(atPath: out, contents: nil), fm.createFile(atPath: err, contents: nil), let o = FileHandle(forWritingAtPath: out), let e = FileHandle(forWritingAtPath: err), let reader = FileHandle(forReadingAtPath: out) else { throw Installer.Failure(L("Brak miejsca na dysku.")) }
        defer { try? o.close(); try? e.close(); try? reader.close() }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.currentDirectoryURL = URL(fileURLWithPath: env.isTest ? env.root : "/")
        p.standardInput = FileHandle.nullDevice; p.standardOutput = o; p.standardError = e
        // Bez pytań, na które nie miałby kto odpowiedzieć, bez hasła i bez usuwania pakietów, o które nikt nie prosił.
        p.environment = ["HOME": env.home, "USER": NSUserName(), "LOGNAME": NSUserName(), "TMPDIR": NSTemporaryDirectory(), "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                         "HOMEBREW_NO_ASK": "1", "HOMEBREW_NO_SUDO": "1", "HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_AUTOREMOVE": "1", "HOMEBREW_NO_COLOR": "1", "HOMEBREW_NO_EMOJI": "1", "HOMEBREW_NO_ENV_HINTS": "1"]
        do { try p.run() } catch { throw Installer.Failure(L("Nie udało się uruchomić Homebrew.")) }
        let start = Date()
        var rest = "", stopped = false, late = false
        func read() {
            guard let line, let d = try? reader.readToEnd(), !d.isEmpty else { return }
            rest += String(decoding: d, as: UTF8.self)
            while let n = rest.firstIndex(where: \.isNewline) { line(String(rest[..<n])); rest = String(rest[rest.index(after: n)...]) }
        }
        while p.isRunning {
            // Zwykły sen kończy się od razu po anulowaniu zadania.
            await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { c.resume() } }
            read()
            if !stopped, Task.isCancelled || Date().timeIntervalSince(start) > limit { stopped = true; late = !Task.isCancelled; p.interrupt() }
        }
        read()
        let data = fm.contents(atPath: out) ?? Data(), errors = String(decoding: fm.contents(atPath: err) ?? Data(), as: UTF8.self)
        if keeps {
            try? fm.createDirectory(atPath: env.data, withIntermediateDirectories: true)
            try? ("$ brew " + arguments.joined(separator: " ") + "\n" + String(decoding: data, as: UTF8.self) + errors).write(toFile: log, atomically: true, encoding: .utf8)
        }
        if stopped, p.terminationStatus != 0 { if late { throw Installer.Failure(L("Homebrew nie odpowiada od dłuższego czasu, więc go zatrzymałem.")) } else { throw CancellationError() } }
        return (p.terminationStatus, data, errors)
    }
}
