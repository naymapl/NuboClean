import Foundation

/// Program działający w chwili skanowania. Jego plików nie zaznaczamy z góry.
public struct Running: Sendable {
    let ids: Set<String>
    let names: Set<String>
    public init(ids: [String], names: [String]) {
        self.ids = Set(ids.map { $0.lowercased() })
        self.names = Set(names.map(Names.plain).filter { $0.count >= 3 })
    }
    public static let none = Running(ids: [], names: [])

    func uses(_ name: String) -> Bool {
        let id = Names.owner(name).id
        return ids.contains { id == $0 || id.hasPrefix($0 + ".") || (Names.isIdentifier(id) && $0.hasPrefix(id + ".")) }
            || names.contains(Names.plain(id))
    }
}

/// Tylko czyta. Zwraca listy do obejrzenia.
public struct DiskScanner: Sendable {
    public let env: Env
    public let guardian: Guardian
    let running: Running
    /// Bez pełnego dostępu do dysku nie zaglądamy do kontenerów: każda próba to okno z pytaniem.
    let fullAccess: Bool
    let factory: ItemFactory

    public init(env: Env, running: Running, fullAccess: Bool) {
        self.env = env
        self.running = running
        self.fullAccess = fullAccess
        guardian = Guardian(env: env)
        factory = ItemFactory(env: env, guardian: guardian, fullAccess: fullAccess)
    }

    private func children(_ folder: String) -> [String] { FS.list(folder).map { folder + "/" + $0 } }
    /// W listach do sprzątania chronionych rzeczy w ogóle nie pokazujemy.
    private func usable(_ items: [Item?]) -> [Item] { items.compactMap { $0 }.filter { $0.confidence != .locked } }

    // MARK: - Pamięć podręczna

    public func caches() -> [Batch] {
        let lib = env.library
        let programs = usable((children(lib + "/Caches") + children(env.cache)).map { path in
            let busy = running.uses(FS.name(path))
            return factory.make(path, .cache, reason: busy ? L("Program działa. Zamknij go przed czyszczeniem") : "", preselected: !busy)
        })
        var inner: [Item?] = []
        for name in FS.list(lib + "/Application Support") where !Guardian.isApple(name) && !Guardian.systemNames.contains(name.lowercased()) {
            chromium(lib + "/Application Support/" + name, depth: 4) { path in
                let busy = running.uses(name)
                let sub = path.dropFirst((lib + "/Application Support/").count)
                let pages = Guardian.offlinePagesProfile(path) != nil
                inner.append(factory.make(path, .appCache, title: String(sub), pages ? .unsure : .sure,
                                          reason: busy ? L("Program działa. Zamknij go przed czyszczeniem") : pages ? L("Pliki stron, także te do pracy bez internetu. Pobiorą się ponownie") : "", preselected: !busy))
            }
        }
        var containers: [Item?] = []
        if fullAccess {
            for name in FS.list(lib + "/Containers") where !Guardian.isApple(name) {
                let path = lib + "/Containers/" + name + "/Data/Library/Caches"
                guard FS.isDirectory(path) else { continue }
                let busy = running.uses(name)
                containers.append(factory.make(path, .containerCache, title: name, reason: busy ? L("Program działa. Zamknij go przed czyszczeniem") : "", preselected: !busy))
            }
        }
        let tools = Guardian.devCaches(env).map { factory.make($0.path, .devCache, title: $0.title, reason: $0.note, preselected: true) }
            + children(env.home + "/.cache").map { factory.make($0, .devCache, .unsure, reason: L("Może zawierać duże pobrane pliki, np. modele")) }
        let system = usable((children(env.system("/Library/Caches")) + children(env.system("/Library/Logs"))).map { factory.make($0, .systemCache) })

        // Plików stron bywa kilkadziesiąt folderów po parę kilobajtów. Pokazujemy te, które coś dają.
        let pages = factory.measured(usable(inner), minimum: 4096).filter { Guardian.offlinePagesProfile($0.path) == nil || $0.size.total >= 1_000_000 }

        return [
            Batch(id: "programs", title: L("Programy"), note: L("Programy odtworzą te pliki same."), items: factory.measured(programs, minimum: 4096)),
            Batch(id: "inner", title: L("Wewnątrz danych programów"), note: L("Pamięć podręczna stron i grafiki. Ustawienia i konta zostają."), items: pages),
            Batch(id: "containers", title: L("Programy w piaskownicy"), note: L("Czyszczona jest sama zawartość folderu Caches."), items: factory.measured(usable(containers), minimum: 4096)),
            Batch(id: "tools", title: L("Narzędzia programistyczne"), note: L("Potrzebne pakiety pobiorą się ponownie."), items: factory.measured(usable(tools), minimum: 4096)),
            Batch(id: "system", title: L("Wspólne dla całego Maca"), note: L("Tylko foldery innych firm. Plików macOS nie ruszamy."), items: factory.measured(system, minimum: 4096)),
        ].filter { !$0.items.isEmpty }
    }

    private func chromium(_ folder: String, depth: Int, found: (String) -> Void) {
        guard depth > 0, FS.isDirectory(folder) else { return }
        let names = FS.list(folder)
        guard names.count < 2000 else { return }
        let engine = Guardian.looksLikeChromium(folder)
        for name in names {
            let path = folder + "/" + name
            if engine, Guardian.chromiumCaches.contains(name.lowercased()) { found(path) }
            else if engine, name == "WebStorage" {
                for n in FS.list(path) {
                    let pages = path + "/" + n + "/CacheStorage"
                    if Guardian.offlinePagesProfile(pages) != nil, FS.isDirectory(pages) { found(pages) }
                }
            }
            else if engine, name == "Service Worker" { if FS.isDirectory(path + "/CacheStorage") { found(path + "/CacheStorage") } }
            else if !name.lowercased().hasSuffix(".app") { chromium(path, depth: depth - 1, found: found) }
        }
    }

    // MARK: - Zbędne pliki

    public func junk() -> [Batch] {
        let now = Date(), day = 86_400.0
        func age(_ path: String) -> Double { FS.info(path).map { now.timeIntervalSince($0.modified) / day } ?? 0 }

        let installers = usable((children(env.home + "/Downloads") + children(env.library + "/iTunes/iPhone Software Updates")
                                 + children(env.library + "/iTunes/iPad Software Updates")).map {
            factory.make($0, .installer, .unsure, reason: L("Upewnij się, że masz skąd pobrać go ponownie"))
        })

        var builds: [Item?] = children(env.library + "/Developer/Xcode/DerivedData").map {
            factory.make($0, .build, title: "Xcode: " + FS.name($0), reason: L("Powstanie przy następnym budowaniu"), preselected: true)
        }
        let skip: Set<String> = ["Library", "Documents", "Desktop", "Pictures", "Movies", "Music", "Public", "Applications"]
        for name in FS.list(env.home) where !name.hasPrefix(".") && !skip.contains(name) {
            findBuilds(env.home + "/" + name, depth: 7) { path in
                let title = FS.name(FS.parent(path)) + " / " + FS.name(path)
                builds.append(factory.make(path, .build, title: title, .unsure, reason: L("Przed dalszą pracą nad projektem trzeba go zbudować od nowa")))
            }
        }

        // Tymczasowe: wybieramy z góry tylko te, których od tygodnia nic nie zmieniło.
        var temps = factory.measured(usable(children(env.temp).map { factory.make($0, .temp) }), minimum: 4096)
        for i in temps.indices {
            let days = temps[i].size.newest.map { now.timeIntervalSince($0) / day } ?? 0
            let busy = running.uses(temps[i].title)
            temps[i].preselected = days > 7 && !busy && !temps[i].admin
            if busy { temps[i].reason = L("Program działa. Zamknij go przed czyszczeniem") }
            else if days <= 7 { temps[i].reason = L("Używany w ostatnim tygodniu") }
        }
        let logs = usable(children(env.library + "/Logs").map { path in
            let busy = running.uses(FS.name(path))
            return factory.make(path, .log, reason: busy ? L("Program działa") : "", preselected: !busy && age(path) > 7)
        })
        let relocated = usable(children(env.system("/Users/Shared")).map {
            factory.make($0, .relocated, .unsure, reason: L("Pliki odłożone przez instalator macOS przy aktualizacji. Zajrzyj do środka"))
        })
        let ports = usable([factory.make(env.system("/opt/local"), .packageManager, title: "MacPorts", .unsure,
                                         reason: L("Menedżer pakietów. Usuń, jeśli nie używasz polecenia port"))])

        return [
            Batch(id: "installers", title: L("Instalatory"), note: L("Obrazy i pakiety instalacyjne z folderu Pobrane."), items: factory.measured(installers)),
            Batch(id: "builds", title: L("Pozostałości po budowaniu"), note: L("Foldery, które da się odtworzyć z plików projektu. Dokumentów i Biurka nie przeszukujemy."), items: factory.measured(usable(builds), minimum: 1_000_000)),
            Batch(id: "temp", title: L("Pliki tymczasowe"), items: temps),
            Batch(id: "logs", title: L("Dzienniki"), items: factory.measured(logs, minimum: 4096)),
            Batch(id: "relocated", title: L("Po aktualizacjach macOS"), items: factory.measured(relocated)),
            Batch(id: "ports", title: L("Menedżery pakietów"), items: factory.measured(ports)),
        ].filter { !$0.items.isEmpty }
    }

    private func findBuilds(_ folder: String, depth: Int, found: (String) -> Void) {
        guard depth > 0 else { return }
        for name in FS.list(folder) {
            let path = folder + "/" + name
            guard FS.isDirectory(path), !name.lowercased().hasSuffix(".app"), name != ".git" else { continue }
            if Guardian.isBuildFolder(path) { found(path) } else if !name.hasPrefix(".") || depth > 6 { findBuilds(path, depth: depth - 1, found: found) }
        }
    }

    // MARK: - Pliki programu

    /// Program i wszystko, co do niego należy. Pierwszy na liście jest sam program.
    public func files(of app: AppInfo, in inventory: Inventory) -> [Item] {
        guard var bundle = factory.make(app.path, .app, title: FS.name(app.path), preselected: true) else { return [] }
        bundle.preselected = bundle.confidence == .sure   // także wtedy, gdy potrzebne będzie hasło
        let signature = Signature.read(app.path)
        var found: [Item] = []
        let twins = app.lowerID.flatMap { inventory.byID[$0] }.map { $0.subtracting([app.path]) } ?? []

        /// Czy nazwa należy do tego programu i jak bardzo można temu ufać.
        func match(_ name: String) -> (Confidence, String)? {
            let owner = Names.owner(name)
            if signature.groups.contains(name.lowercased()) || signature.groups.contains((name as NSString).deletingPathExtension.lowercased()) {
                let shared = inventory.vendors[Names.vendor(owner.id)].map { $0 != app.name } ?? false
                return shared ? (.unsure, L("Może służyć też innym programom tej firmy")) : (.sure, L("Grupa z podpisu programu"))
            }
            if Names.isIdentifier(owner.id), let hit = inventory.owners(of: owner.id, preferring: app.path, helpersIn: env.library + "/Application Support"), hit.apps.contains(app.path) {
                guard !Names.genericIDs.contains(hit.id) else { return (.unsure, L("Identyfikator używany przez wiele programów")) }
                let main = app.lowerID ?? ""
                // Identyfikatory cudzych bibliotek w środku programu niczego nie dowodzą.
                guard hit.id == main || Names.vendor(hit.id) == Names.vendor(main) else { return nil }
                let others = hit.apps.subtracting([app.path])
                if let other = others.first { return (.unsure, L("Wspólny identyfikator z: \(FS.name(other))")) }
                if hit.id != owner.id, hit.id.split(separator: ".").count < 3 { return (.unsure, L("Podobny identyfikator")) }
                return (.sure, L("Identyfikator programu"))
            }
            // „com.firma.program-updater”
            if let main = app.lowerID, main.split(separator: ".").count >= 3, !Names.genericIDs.contains(main), owner.id.hasPrefix(main), inventory.byID[owner.id] == nil,
               let mark = owner.id.dropFirst(main.count).first, "-_ ".contains(mark) {
                let rest = owner.id.dropFirst(main.count + 1)
                return Names.helpers.contains { rest == $0 || rest.hasSuffix($0) } ? (.sure, L("Pomocnik tego programu")) : (.unsure, L("Podobny identyfikator"))
            }
            var plain = Names.plain(owner.id)
            if app.names.contains(plain) { return (.unsure, twins.isEmpty ? L("Tylko zgodna nazwa") : L("Tylko zgodna nazwa, a program jest też w innym miejscu")) }
            // Raporty awarii: Program-2026-12-26-….ips
            if let r = owner.id.range(of: #"[-_]\d{4}-\d{2}-\d{2}"#, options: .regularExpression) {
                plain = Names.plain(String(owner.id[..<r.lowerBound]))
                if app.names.contains(plain) { return (.unsure, L("Raport awarii o tej nazwie")) }
            }
            // CrashReporter: Program_UUID.plist
            if let r = owner.id.range(of: "_[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", options: .regularExpression),
               app.names.contains(Names.plain(String(owner.id[..<r.lowerBound]))) { return (.unsure, L("Ślad po awarii programu o tej nazwie")) }
            return nil
        }

        /// To samo dla programów Apple, które instaluje się samemu.
        func matchApple(_ name: String) -> (Confidence, String)? {
            guard let main = app.lowerID, main.hasPrefix("com.apple."), Guardian.isOptionalApple(name) else { return nil }
            let id = Names.owner(name).id
            if id == main || id.hasPrefix(main + ".") { return (.sure, L("Identyfikator programu")) }
            if main == "com.apple.dt.xcode", id.hasPrefix("com.apple.dt.") {
                return id.contains("commandlinetools") ? (.unsure, L("Używają go też narzędzia wiersza poleceń")) : (.sure, L("Składnik Xcode'a"))
            }
            return main.hasPrefix("com.apple.iwork.") && id == "com.apple.iwork" ? (.unsure, L("Wspólne dla Pages, Numbers i Keynote")) : nil
        }

        let vendorRoots = Set(Guardian.vendorRoots(env))
        for root in Guardian.dataRoots(env) {
            for name in FS.list(root) {
                let path = root + "/" + name
                if let client = Names.webKitClient(name) {
                    if root == env.temp || root == env.cache, let (c, _) = match(client), c == .sure, let i = factory.make(path, .appFile, reason: L("Pamięć podręczna stron w tym programie")) { found.append(i) }
                    continue
                }
                if Guardian.isApple(name) {
                    if let (confidence, why) = matchApple(name), let i = factory.make(path, .appFile, confidence, reason: why) { found.append(i) }
                    continue
                }
                if root.hasSuffix("/Containers") || root.hasSuffix("/Application Scripts"), UUID(uuidString: name) != nil {
                    if fullAccess, let owner = containerOwner(path), let (confidence, why) = Guardian.isApple(owner) ? matchApple(owner) : match(owner),
                       let i = factory.make(path, .appFile, title: owner, confidence, reason: why) { found.append(i) }
                    continue
                }
                if root.hasSuffix("/LaunchAgents") || root.hasSuffix("/LaunchDaemons"), let program = Self.program(of: path), FS.isInside(program, app.path) {
                    if let i = factory.make(path, .appFile, reason: L("Uruchamia ten program")) { found.append(i) }
                    continue
                }
                if let (confidence, why) = match(name) {
                    if guardian.holdsSaves(path) {
                        for sub in FS.list(path) where sub != ".DS_Store" { if let i = factory.make(path + "/" + sub, .appFile, title: name + "/" + sub, confidence, reason: why) { found.append(i) } }
                    } else if let i = factory.make(path, .appFile, confidence, reason: why) { found.append(i) }
                } else if FS.isInside(app.path, path) {
                    if let i = factory.make(path, .appFile, .unsure, reason: L("Folder, w którym leży program")) { found.append(i) }
                } else if vendorRoots.contains(root), !Guardian.systemNames.contains(name.lowercased()), FS.isDirectory(path) {
                    for sub in FS.list(path) {
                        if let (confidence, why) = match(sub), let i = factory.make(path + "/" + sub, .appFile, title: name + "/" + sub, confidence, reason: why) { found.append(i) }
                    }
                }
            }
        }
        if app.lowerID == "com.apple.dt.xcode" {
            for (name, note) in Guardian.xcodeFolders {
                if let i = factory.make(env.library + "/Developer/" + name, .appFile, note.isEmpty ? .sure : .unsure, reason: note.isEmpty ? L("Składnik Xcode'a") : note) { found.append(i) }
            }
        }
        let receipts = Guardian.receipts(env)
        if let main = app.lowerID, !Names.genericIDs.contains(main) {
            for name in FS.list(receipts) {
                let id = (name as NSString).deletingPathExtension.lowercased()
                if id == main || id.hasPrefix(main + "."), Guardian.isReceipt(receipts + "/" + name, env), let i = factory.make(receipts + "/" + name, .appFile, reason: L("Spis plików po instalatorze")) { found.append(i) }
            }
        }
        if !twins.isEmpty { for i in found.indices where found[i].confidence == .sure { found[i].confidence = .unsure; found[i].reason = L("Ten sam program jest też w: \(FS.parent(twins.first!))") } }
        for i in found.indices { found[i].preselected = found[i].confidence == .sure && (bundle.admin || FS.parent(found[i].path) != receipts) }   // dla samego spisu nie warto pytać o hasło
        return factory.measured([bundle]) + factory.measured(found)
    }

    private func containerOwner(_ path: String) -> String? {
        NSDictionary(contentsOfFile: path + "/.com.apple.containermanagerd.metadata.plist")?["MCMMetadataIdentifier"] as? String
    }

    static func program(of plist: String) -> String? {
        guard let d = NSDictionary(contentsOfFile: plist) else { return nil }
        return d["Program"] as? String ?? (d["ProgramArguments"] as? [String])?.first
    }

    // MARK: - Resztki

    /// Dane bez właściciela, pogrupowane po programie. Nic nie jest zaznaczone z góry.
    public func leftovers(in inventory: Inventory) -> [Batch] {
        var items: [(group: String, item: Item)] = []
        let named: Set<String> = [env.library + "/Application Support", env.library + "/Logs", env.system("/Library/Application Support"),
                                  env.system("/Users/Shared"), env.system("/Users/Shared/Library/Application Support")]
        let skipped: Set<String> = [env.temp, env.library + "/Logs/DiagnosticReports", env.library + "/Application Support/CrashReporter"]

        for root in Guardian.dataRoots(env) where !skipped.contains(root) {
            for name in FS.list(root) where !Guardian.isApple(name) && !Guardian.systemNames.contains(name.lowercased()) {
                let path = root + "/" + name, owner = Names.owner(name)
                if root.hasSuffix("/LaunchAgents") || root.hasSuffix("/LaunchDaemons") {
                    guard let program = Self.program(of: path), program.hasPrefix("/"), !FS.exists(program) else { continue }
                    if let i = factory.make(path, .leftover, reason: L("Uruchamia program, którego już nie ma")) { items.append((owner.id, i)) }
                    continue
                }
                if running.uses(name) { continue }
                if Names.isIdentifier(owner.id) {
                    if inventory.owners(of: owner.id) != nil { continue }
                    // „com.firma” przy zainstalowanym „com.firma.program” to nie resztka.
                    if inventory.byID.keys.contains(where: { $0.hasPrefix(owner.id + ".") }) { continue }
                    let sibling = inventory.vendors[Names.vendor(owner.id)]
                    let last = owner.id.split(separator: ".").last.map { Names.plain(String($0)) } ?? ""
                    let alike = inventory.names[last]?.first
                    let (confidence, why): (Confidence, String) =
                        if Names.isShared(owner.id) { (.unsure, L("Wspólny składnik wielu programów")) }
                        else if let sibling { (.unsure, L("Ta sama firma co \(sibling)")) }
                        else if let alike { (.unsure, L("Podobna nazwa do \(FS.name(alike))")) }
                        else { (.sure, L("Nie ma programu o tym identyfikatorze")) }
                    if let i = factory.make(path, .leftover, confidence, reason: why) { items.append((owner.id, i)) }
                } else if named.contains(root), !name.hasPrefix("."), !Guardian.isRelocated(name) {
                    let plain = Names.plain(owner.id)
                    guard plain.count >= 2, inventory.names[plain] == nil, !contains(program: path) else { continue }
                    let vendor = inventory.byID.keys.contains { $0.split(separator: ".").dropFirst().first.map { Names.plain(String($0)) } == plain }
                    let alike = inventory.names.first { $0.key.count >= 5 && plain.count >= 5 && ($0.key.hasPrefix(plain) || plain.hasPrefix($0.key)) }?.value.first
                    let hidden = inventory.apps.first { $0.isHidden && FS.isInside($0.path, path) }
                    let why = Known.note(name) ?? hidden.map { L("W środku jest ukryty program: \($0.name)") } ?? (vendor ? L("Nazwa firmy, której program masz zainstalowany") : nil) ?? alike.map { L("Podobna nazwa do \(FS.name($0))") } ?? L("Nie wiadomo, do czego należy")
                    if guardian.holdsSaves(path) {
                        for sub in FS.list(path) where sub != ".DS_Store" { if let i = factory.make(path + "/" + sub, .leftover, .unsure, reason: why) { items.append((plain, i)) } }
                    } else if let i = factory.make(path, .leftover, .unsure, reason: why) {
                        items.append((plain, i))
                    }
                }
            }
        }
        let measured = Dictionary(uniqueKeysWithValues: factory.measured(items.map(\.item)).map { ($0.path, $0) })
        let keys = Programs.keys(for: Set(items.map(\.group)))
        let groups = Dictionary(grouping: items, by: { keys[$0.group] ?? $0.group }).map { key, members in
            let list = members.compactMap { m in measured[m.item.path].map { (group: m.group, item: $0) } }.filter { $0.item.confidence != .locked }.sorted { $0.item.size.total > $1.item.size.total }
            let known = Programs.known(key)
            // Folder ma zwykle ładniejszą nazwę niż identyfikator.
            let source = list.first { !Names.isIdentifier($0.group) } ?? list.first
            let title = known?.name ?? source.map { Programs.pretty($0.item.title, key: Names.isIdentifier($0.group) ? key : "") } ?? key
            let genre = known?.isGame == true ? .game : key == Programs.common ? .parts : Genre.of([key, title] + list.map { FS.name($0.item.path) })
            let vague = L("Nie wiadomo, do czego należy"), missing = genre == .unknown ? vague : L("Nie znaleziono tego programu na tym Macu")
            let reasons = list.map(\.item.reason).filter { $0 != vague && $0 != L("Nie ma programu o tym identyfikatorze") }
            let described = list.lazy.compactMap { Known.note(FS.name($0.item.path)) }.first
            let note = [known?.note, described].compactMap { $0 }.first { !$0.isEmpty } ?? reasons.first
                ?? (list.contains { $0.item.confidence == .sure } ? (genre == .game ? L("Gra, której już nie ma na tym Macu") : L("Nie ma go już na tym Macu")) : missing)
            return Batch(id: key, title: title, note: note, genre: genre, items: list.map(\.item))
        }
        .filter { !$0.items.isEmpty }
        // Puste foldery i pliki po wielu programach to jeden wiersz, a nie kilkadziesiąt.
        let empty = groups.filter { $0.items.allSatisfy { $0.size.total == 0 && !$0.size.unreadable } }
        let gone = empty.count > 1 ? Set(empty.map(\.id)) : []
        let hollow = gone.isEmpty ? [] : [Batch(id: "puste", title: L("Puste foldery i pliki"), note: L("Ślady po \(gone.count) programach, nic nie zajmują"), genre: .empty,
                                                items: empty.flatMap(\.items).sorted { FS.name($0.path).lowercased() < FS.name($1.path).lowercased() })]
        return groups.filter { !gone.contains($0.id) }.sorted { $0.total == $1.total ? $0.title.lowercased() < $1.title.lowercased() : $0.total > $1.total } + hollow
    }

    /// Folder, w którym siedzi działający program (np. Steam z grami), nie jest resztką.
    private func contains(program path: String) -> Bool {
        running.names.contains(Names.plain(FS.name(path)))
    }
}
