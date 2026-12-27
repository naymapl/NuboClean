import AppKit
import SwiftUI
import CleanCore

enum Screen: Hashable {
    case overview, junk, caches, explore, apps, updates, leftovers, history
    var title: String {
        switch self {
        case .overview: L("Przegląd")
        case .junk: L("Zbędne pliki")
        case .caches: L("Pamięć podręczna")
        case .explore: L("Duże foldery i pliki")
        case .apps: L("Odinstaluj")
        case .updates: L("Aktualizacje")
        case .leftovers: L("Resztki po programach")
        case .history: L("Historia")
        }
    }
}

enum Access {
    /// Pełny dostęp poznajemy po tym, czy da się otworzyć plik, którego macOS strzeże.
    static var isFull: Bool {
        let f = open("/Library/Application Support/com.apple.TCC/TCC.db", O_RDONLY)
        guard f >= 0 else { return false }
        close(f)
        return true
    }
    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }
}

/// Zatwierdzany zestaw plików i to, co się z nim stało.
@MainActor
final class Pending: ObservableObject, Identifiable {
    enum Step { case review, working, done }
    let items: [Item]
    let origin: Screen
    let app: AppInfo?
    @Published var mode = Mode.trash
    @Published var step = Step.review
    @Published var progress = 0
    @Published var outcomes: [Outcome] = []
    /// Ikony do animacji, zebrane przed usunięciem, bo potem plików już nie ma.
    private(set) var icons: [NSImage] = []
    private(set) var began = Date()
    private(set) var finished: Date?
    @Published private(set) var settled = false
    var isClean: Bool { step == .done && !outcomes.isEmpty && outcomes.allSatisfy(\.isDone) }
    /// Tyle już usunięto, także w połowie pracy.
    /// Ile miejsca naprawdę przybyło albo przybędzie po opróżnieniu Kosza.
    var doneFrees: Int64 { Size.frees(of: outcomes.isEmpty ? items.prefix(progress).map(\.size) : outcomes.filter(\.isDone).map(\.item.size)) }
    var doneBytes: Int64 {
        outcomes.isEmpty ? items.prefix(progress).reduce(0) { $0 + $1.size.total } : outcomes.filter(\.isDone).reduce(0) { $0 + $1.item.size.total }
    }

    @MainActor func start() {
        if icons.isEmpty { icons = items.prefix(Finale.most).map { icon($0.path) } }
        began = Date()
        finished = nil
        settled = false
        step = .working
    }
    @MainActor func finish(_ result: [Outcome]) async {
        if asking { asking = false }
        // Gdy coś zostało, po animacji pokaże się lista. Nie przerywamy jej w pół ruchu.
        if !result.allSatisfy(\.isDone) {
            let rest = Finale.shut(icons.count) - Date().timeIntervalSince(began)
            if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
        }
        let end = Date()
        finished = end
        outcomes = result
        step = .done
        Task {
            let last = Finale.length(Finale.drops(icons.count, end: end.timeIntervalSince(began)))
            try? await Task.sleep(for: .seconds(max(last - Date().timeIntervalSince(began), 0) + 0.1))
            settled = true
        }
    }

    init(items: [Item], origin: Screen, app: AppInfo?) { self.items = items; self.origin = origin; self.app = app }

    var total: Int64 { items.reduce(0) { $0 + $1.size.total } }
    var frees: Int64 { Size.frees(of: items.map(\.size)) }
    /// Na ekranie jest okno macOS z hasłem.
    @Published var asking = false { didSet { if oldValue, !asking { began = Date() } } }
    /// Anulowane przy haśle i to, co na nie czekało. Można spróbować jeszcze raz.
    var waiting: [Item] { outcomes.filter { $0.status == .needsAdmin || $0.status == .skipped(Remover.waits) }.map(\.item) }
}

@MainActor
final class AppModel: ObservableObject {
    let env: Env
    @Published var sidebar: Screen? = .overview { didSet { if let sidebar { if sidebar != section, !search.isEmpty { search = "" }; section = sidebar; scanIfNeeded(sidebar) } } }
    @Published private(set) var section = Screen.overview
    @Published private(set) var groups: [Screen: [Batch]] = [:]
    @Published private(set) var scanning: Set<Screen> = []
    /// Każdy ekran ma własne zaznaczenia. Ten sam plik bywa na dwóch listach, a w resztkach nic nie może zaznaczyć się samo.
    @Published private var marks: [Screen: Set<String>] = [:]
    /// Zaznaczenia na bieżącym ekranie.
    var selected: Set<String> {
        get { marks[section] ?? [] }
        set { marks[section] = newValue }
    }
    @Published var expanded: [String: Bool] = [:]
    @Published var showAll: Set<String> = []
    @Published var search = ""
    /// Rośnie po ⌘F, żeby kursor wskoczył do wyszukiwarki.
    @Published var finds = 0
    /// Zwinięty pasek boczny pokazuje same ikony. Program pamięta to po zamknięciu.
    @Published var isCompact = UserDefaults.standard.bool(forKey: "waski-pasek") { didSet { UserDefaults.standard.set(isCompact, forKey: "waski-pasek") } }
    @Published private(set) var fullAccess = Access.isFull
    @Published var pending: Pending? { didSet { if pending == nil, oldValue != nil { restartIfReady() } } }
    @Published var toClose: CloseQuestion?

    @Published private(set) var apps: [AppInfo] = [] { didSet { compareVersions() } }
    @Published var app: AppInfo? { didSet { if app != oldValue { scanApp() } } }
    @Published private(set) var appFiles: [Item] = []
    @Published private(set) var isReadingApp = false
    @Published private(set) var appIsRunning = false
    @Published private(set) var history: [Journal.Entry] = []
    @Published var historyError: String?
    private var inventory: Inventory?
    /// Rozmiary i ślady użycia; pojawiają się na liście w miarę liczenia.
    @Published private(set) var facts: [String: AppFacts] = [:]
    /// Ostatni pełny komplet. Według niego się sortuje, żeby lista nie skakała w trakcie liczenia.
    @Published private(set) var ranking: [String: AppFacts] = [:]
    @Published private(set) var isSizing = false
    private var sizing: Task<Void, Never>?
    @Published private(set) var mac = MacInfo()
    @Published private(set) var savings = Journal.Savings()

    // Aktualizacje. Z siecią łączymy się tylko po wejściu na ten ekran, najwyżej raz na dobę, albo po kliknięciu odświeżania.
    @Published private(set) var updates: [AppUpdate] = []
    @Published private(set) var updatesDate: Date?
    @Published private(set) var updatesError: String?
    @Published private(set) var notes: [String: [NoteLine]] = [:]
    @Published var update: String? { didSet { loadNotes() } }
    /// Adresy na GitHubie wpisane ręcznie, według ścieżki programu.
    @Published private(set) var addresses: [String: String] = [:]
    @Published var installs: [String: Install] = [:]
    @Published var toQuit: QuitQuestion?
    // Homebrew: nic, gdy go nie ma na Macu.
    @Published private(set) var brew: Homebrew.Saved?
    @Published private(set) var brewError: String?
    @Published private(set) var isCheckingBrew = false
    /// Zaktualizowane przed chwilą. Zostają na liście do odświeżenia, żeby było widać, że się udało.
    @Published private(set) var upgraded: [BrewPackage] = []
    let hasBrew: Bool
    // Nowa wersja samego NuboClean (OwnUpdate.swift).
    let ownPath = Bundle.main.bundlePath
    @Published var own: AppUpdate?
    @Published var showsOwn = false
    @Published var ownFailed = false
    @Published private(set) var needsRestart = false
    @Published var isCheckingOwn = false
    var ownTried = Date.distantPast
    private var queue: [Job] = []
    private var installing: Task<Void, Never>?
    private var current: (path: String, work: Task<Void, Never>)?
    var newVersions: Int {
        let isListed = updates.contains { $0.path == ownPath && $0.state == .available }
        return updates.filter { $0.state == .available }.count + packages.filter { !$0.isPinned }.count + (own == nil || isListed || needsRestart ? 0 : 1)
    }

    init() {
        if let root = ProcessInfo.processInfo.environment["NUBOCLEAN_TEST_ROOT"] {
            // Zły folder próbny nie może po cichu przełączyć na prawdziwy dysk.
            guard let test = Env.test(root: root) else { fatalError("Nieprawidłowy NUBOCLEAN_TEST_ROOT") }
            env = test
        } else { env = .live }
        hasBrew = Homebrew(env: env) != nil
    }

    var isBusy: Bool { section == .overview ? isMeasuring : scanning.contains(section) }

    /// Skany, z których korzysta ekran startowy.
    private static let measured: [Screen] = [.junk, .caches, .leftovers]
    var isMeasuring: Bool { Self.measured.contains(where: scanning.contains) }
    /// Tyle program sam zaznaczyłby do usunięcia: tylko pewne rzeczy, które da się odtworzyć.
    var ready: Int64 { [Screen.junk, .caches].flatMap { groups[$0] ?? [] }.flatMap(\.items).filter(\.preselected).reduce(0) { $0 + $1.size.frees } }

    private func refreshOverview() {
        let journal = Remover(env: env).journal
        Task {
            let (info, sum) = await Task.detached(priority: .userInitiated) { (MacInfo.read(), journal.savings()) }.value
            mac = info
            savings = sum
        }
    }

    func refreshAccess() {
        let now = Access.isFull
        if now != fullAccess { fullAccess = now }
        refreshRunning()
        if section == .updates { compareVersions() }   // program mógł się właśnie sam zaktualizować
        refreshOverview()   // wskaźnik miejsca w pasku bocznym widać z każdego ekranu
    }

    private func scanner() -> DiskScanner {
        let running = NSWorkspace.shared.runningApplications
        let names = running.flatMap { [$0.localizedName, $0.executableURL?.lastPathComponent, $0.bundleURL?.deletingPathExtension().lastPathComponent].compactMap { $0 } }
        return DiskScanner(env: env, running: env.isTest ? .none : Running(ids: running.compactMap(\.bundleIdentifier), names: names), fullAccess: env.isTest || fullAccess)
    }

    // MARK: Skanowanie

    func scanIfNeeded(_ s: Screen) {
        if s == .overview { refreshOverview(); Self.measured.forEach(scanIfNeeded); return }
        if s == .updates {
            let isFresh = Updates(env: env).saved().map { Date().timeIntervalSince($0.date) < 86_400 } ?? false
            // Homebrew sprawdza się osobno, a po błędzie nie próbuje sam w kółko.
            if isFresh, brewError == nil, let b = Homebrew(env: env), b.saved().map({ Date().timeIntervalSince($0.date) >= 86_400 }) ?? true { checkBrew() }
            if !isFresh { scan(s) } else if apps.isEmpty { checkVersions(online: false) } else { compareVersions() }
            return
        }
        if s == .history || (s == .apps ? apps.isEmpty : groups[s] == nil) { scan(s) }
        else if s == .apps, ranking.isEmpty, !isSizing { measureApps() }
    }

    func scan(_ s: Screen) {
        if s == .overview { refreshOverview(); Self.measured.forEach(scan); return }
        guard !scanning.contains(s) else { return }
        if s == .history { history = Journal.load(env); return }
        if s == .updates { checkVersions(); return }
        scanning.insert(s)
        let scanner = scanner(), env = env
        Task {
            if s == .apps || s == .leftovers || s == .explore {
                let fresh = await Task.detached(priority: .userInitiated) { Inventory.load(env) }.value
                inventory = fresh
                apps = fresh.apps
                if let a = app { app = fresh.apps.first { $0.path == a.path }; scanApp() }
                if s == .apps { measureApps() }
            }
            if s != .apps {
                let inventory = inventory
                let found = await Task.detached(priority: .userInitiated) { () -> [Batch] in
                    switch s {
                    case .junk: return scanner.junk()
                    case .caches: return scanner.caches()
                    case .explore:
                        guard let inventory else { return [] }
                        async let files = scanner.bigFiles(in: inventory)
                        let folders = scanner.explore(in: inventory)
                        return await folders + files
                    default: return inventory.map { scanner.leftovers(in: $0) } ?? []
                    }
                }.value
                let old = Set((groups[s] ?? []).flatMap(\.items).map(\.path))
                marks[s, default: []].subtract(old)
                marks[s, default: []].formUnion(found.flatMap(\.items).filter(\.preselected).map(\.path))
                groups[s] = found
            }
            scanning.remove(s)
        }
    }

    // MARK: Instalowanie aktualizacji

    enum Install: Equatable { case waiting, downloading(Double), fetching, checking, installing, done, package, failed(String, suspicious: Bool)
        var isActive: Bool { switch self { case .waiting, .downloading, .fetching, .checking, .installing: true; default: false } }
    }

    /// Programy, które da się podmienić jednym kliknięciem, bez App Store i bez hasła.
    var updatable: [AppUpdate] {
        updates.filter { $0.state == .available && ($0.proof != .none || cask(for: $0) != nil) && $0.release?.source != .appStore && $0.release?.download != nil && !(installs[$0.path]?.isActive ?? false) && Installer.isReplaceable($0.path) }
    }
    var isInstalling: Bool { installs.values.contains(where: \.isActive) }

    /// Pakiety Homebrew do pokazania osobno. Program z oknem ma już swój wiersz wśród programów, więc nie wchodzi drugi raz.
    var packages: [BrewPackage] {
        (brew?.packages ?? []).filter { p in
            !upgraded.contains(p) && (!p.isCask || !updates.contains { u in p.apps.contains(FS.name(u.path)) && { if case .unknown = u.state { false } else { true } }() })
        }
    }
    var upgradable: [BrewPackage] { packages.filter { !$0.isPinned && !(installs[$0.id]?.isActive ?? false) } }
    /// Programu bez stałego podpisu nie sprawdzimy sami, ale jeśli jest z Homebrew, zrobi to Homebrew.
    func cask(for u: AppUpdate) -> BrewPackage? {
        guard u.state == .available, u.proof == .none, u.release?.source != .appStore else { return nil }
        return brew?.packages.first { $0.isCask && !$0.isPinned && $0.apps.contains(FS.name(u.path)) }
    }

    enum Job {
        case app(AppUpdate, BrewPackage?), package(BrewPackage)
        var key: String { switch self { case .app(let u, _): u.path; case .package(let p): p.id } }
    }

    /// Jeśli któryś program jest otwarty, najpierw pytamy, czy można go zamknąć.
    func requestInstall(_ list: [AppUpdate], _ packages: [BrewPackage] = []) {
        guard !list.isEmpty || !packages.isEmpty else { return }
        let open = list.filter { $0.path != ownPath && !copies(of: $0.path).isEmpty }
        if open.isEmpty { install(list, packages) } else { toQuit = QuitQuestion(updates: list, packages: packages, names: open.map(\.name)) }
    }

    func install(_ list: [AppUpdate], _ packages: [BrewPackage] = []) {
        // NuboClean na końcu, bo potem uruchamia się ponownie.
        let last = list.filter { $0.path == ownPath }, rest = list.filter { $0.path != ownPath }
        let new = (rest.map { Job.app($0, cask(for: $0)) } + packages.map(Job.package) + last.map { Job.app($0, nil) }).filter { !(installs[$0.key]?.isActive ?? false) }
        new.forEach { installs[$0.key] = .waiting }
        queue += new
        guard installing == nil else { return }
        installing = Task {
            while !queue.isEmpty {
                let job = queue.removeFirst()
                guard installs[job.key] == .waiting else { continue }
                let work = Task { switch job { case .app(let u, let p): await installOne(u, p); case .package(let p): await upgradeOne(p) } }
                current = (job.key, work)
                await work.value
                current = nil
            }
            installing = nil
            compareVersions()
            restartIfReady()
        }
    }

    func cancelInstall(_ path: String) {
        if current?.path == path { current?.work.cancel() } else { installs[path] = nil; queue.removeAll { $0.key == path } }
    }

    private func upgradeOne(_ p: BrewPackage) async {
        do {
            try await brewUpgrade(p, key: p.id, quit: { true })
            installs[p.id] = .done
            upgraded.append(p)
        } catch is CancellationError { installs[p.id] = nil }
        catch { installs[p.id] = .failed((error as? Installer.Failure)?.text ?? L("Coś poszło nie tak."), suspicious: false) }
        compareVersions()
    }

    private func brewUpgrade(_ p: BrewPackage, key: String, quit: @escaping @Sendable () async -> Bool) async throws {
        guard let b = Homebrew(env: env) else { throw Installer.Failure(L("Nie ma już Homebrew na tym Macu.")) }
        try await b.upgrade(p, quit: quit, progress: { [weak self] step in
            Task { @MainActor in
                guard let self, self.installs[key]?.isActive == true else { return }
                self.installs[key] = step == .installing ? .installing : .fetching
            }
        })
    }

    private func installOne(_ u: AppUpdate, _ package: BrewPackage?) async {
        let installer = Installer(env: env), path = u.path
        let wasOpen = Flag()
        do {
            let quit: @Sendable () async -> Bool = { [weak self] in
                guard let self else { return false }
                // Samego siebie nie zamykamy: działająca kopia przetrwa podmianę i dopiero potem się uruchomi ponownie.
                return path == self.ownPath ? true : await self.quit(path, wasOpen)
            }
            if let package { try await brewUpgrade(package, key: path, quit: quit) }
            let result: Installer.Outcome = package != nil ? .updated : try await installer.install(u, quit: quit, progress: { [weak self] step in
                Task { @MainActor in
                    guard let self, self.installs[path]?.isActive == true else { return }
                    self.installs[path] = switch step { case .downloading(let p): .downloading(p); case .checking: .checking; case .installing: .installing }
                }
            })
            switch result {
            case .updated:
                installs[path] = .done
                if path == ownPath { needsRestart = true }
                compareVersions()
                forgetIcon(path)
                LSRegisterURL(URL(fileURLWithPath: path) as CFURL, true)
            case .package(let p):
                installs[path] = .package
                NSWorkspace.shared.open(URL(fileURLWithPath: p))
            }
        } catch is CancellationError { installs[path] = nil }
        catch {
            let f = error as? Installer.Failure
            installs[path] = .failed(f?.text ?? L("Coś poszło nie tak. Nic nie zostało zmienione."), suspicious: f?.isSuspicious ?? false)
        }
        // Zamknęliśmy go, więc otwieramy z powrotem, także gdy podmiana się nie udała.
        if wasOpen.value {
            let c = NSWorkspace.OpenConfiguration()
            c.activates = false
            _ = try? await NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: c)
        }
    }

    @MainActor final class Flag { var value = false }
    struct QuitQuestion: Identifiable { let id = UUID(); let updates: [AppUpdate]; let packages: [BrewPackage]; let names: [String] }

    private func quit(_ path: String, _ wasOpen: Flag) async -> Bool {
        let open = copies(of: path)
        guard !open.isEmpty else { return true }
        wasOpen.value = open.contains { $0.bundleURL?.path == path }
        open.forEach { $0.terminate() }
        for _ in 0..<50 { if copies(of: path).isEmpty { return true }; try? await Task.sleep(for: .milliseconds(300)) }
        return false
    }

    private func copies(of path: String) -> [NSRunningApplication] {
        guard !env.isTest else { return [] }
        return NSWorkspace.shared.runningApplications.filter { $0.bundleURL.map { $0.path == path || $0.path.hasPrefix(path + "/") } ?? false }
    }

    // MARK: Aktualizacje

    /// Osobno od programów: Homebrew bywa wolniejszy i nie powinien ich wstrzymywać.
    private func checkBrew() {
        guard !isCheckingBrew, !isInstalling, let b = Homebrew(env: env) else { return }
        isCheckingBrew = true
        Task {
            let r = await Task.detached(priority: .userInitiated) { () -> String? in
                do { _ = try await b.check(); return nil } catch { return (error as? Installer.Failure)?.text ?? L("Homebrew nie odpowiedział.") }
            }.value
            brewError = r
            if r == nil { upgraded = [] }
            isCheckingBrew = false
            compareVersions()
        }
    }

    private func checkVersions(online: Bool = true) {
        guard !scanning.contains(.updates) else { return }
        scanning.insert(.updates)
        if online { checkBrew() }
        let env = env
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> (Inventory, Bool) in
                let fresh = Inventory.load(env), u = Updates(env: env)
                guard online else { return (fresh, true) }
                guard let found = try? await u.check(fresh.apps) else { return (fresh, false) }
                u.save(found)
                return (fresh, true)
            }.value
            updatesError = result.1 ? nil : L("Brak połączenia z internetem")
            if result.1 { notes = [:]; installs = installs.filter { $0.value.isActive } }
            inventory = result.0
            apps = result.0.apps
            scanning.remove(.updates)
            loadNotes()
        }
    }

    func showSavedVersions() { compareVersions() }

    /// Zestawia zapisany wynik z wersjami, które są na dysku teraz.
    private func compareVersions() {
        guard !apps.isEmpty else { return }
        let env = env, list = apps
        Task {
            let packages = await Task.detached(priority: .utility) { Homebrew(env: env)?.saved() }.value
            let r = await Task.detached(priority: .utility) { () -> ([AppUpdate], Date, [String: String])? in
                let u = Updates(env: env)
                return u.saved().map { (u.compare(list, $0), $0.date, u.addresses(list)) }
            }.value
            guard let r, list == apps else { return }
            if updates != r.0 {
                // Opis należy do konkretnego wydania.
                let before = Dictionary(updates.map { ($0.path, $0.release) }, uniquingKeysWith: { a, _ in a })
                for u in r.0 where before[u.path] != .some(u.release) { notes[u.path] = nil }
                updates = r.0
            }
            if brew != packages { brew = packages }
            updatesDate = r.1
            if addresses != r.2 { addresses = r.2 }
            if update == nil || !(r.0.contains { $0.path == update } || (self.packages + upgraded).contains { $0.id == update }) { update = r.0.first { $0.state == .available }?.path ?? self.packages.first?.id } else { loadNotes() }
        }
    }

    func setAddress(_ u: AppUpdate, _ repo: String?, done: @escaping (String?) -> Void) {
        let updates = Updates(env: env)
        Task {
            let ok = await Task.detached(priority: .userInitiated) { await updates.setAddress(u.path, repo) }.value
            if ok { notes[u.path] = nil; installs[u.path] = nil; compareVersions() }
            done(ok ? nil : L("Nie znalazłem pod tym adresem żadnych wydań albo GitHub nie odpowiada."))
        }
    }

    private func loadNotes() {
        guard section == .updates, let path = update, notes[path] == nil, let r = updates.first(where: { $0.path == path })?.release else { return }
        let u = Updates(env: env)
        Task {
            let lines = await Task.detached(priority: .userInitiated) { await u.notes(r) }.value
            // W trakcie mogło pojawić się nowsze wydanie, które ma już swój opis.
            if updates.first(where: { $0.path == path })?.release == r { notes[path] = lines }
        }
    }

    private func measureApps() {
        guard let inventory else { return }
        sizing?.cancel()
        isSizing = true
        let scanner = scanner(), list = apps
        sizing = Task {
            var fresh: [String: AppFacts] = [:], shown = Date()
            await withTaskGroup(of: (String, AppFacts).self) { group in
                var rest = list[...]
                func next() { if let a = rest.popFirst() { group.addTask(priority: .utility) { (a.path, scanner.facts(of: a, in: inventory)) } } }
                for _ in 0..<4 { next() }
                while let (path, f) = await group.next() {
                    if Task.isCancelled { break }
                    fresh[path] = f
                    if Date().timeIntervalSince(shown) > 0.4 { facts.merge(fresh) { $1 }; shown = Date() }
                    next()
                }
            }
            guard !Task.isCancelled else { return }
            facts = fresh
            ranking = fresh
            isSizing = false
        }
    }

    private func scanApp() {
        appFiles = []
        refreshRunning()
        guard let app, let inventory else { return }
        isReadingApp = true
        let scanner = scanner()
        Task {
            let files = await Task.detached(priority: .userInitiated) { scanner.files(of: app, in: inventory) }.value
            guard self.app == app else { return }
            marks[.apps, default: []].subtract(files.map(\.path))
            marks[.apps, default: []].formUnion(files.filter(\.preselected).map(\.path))
            appFiles = files
            isReadingApp = false
        }
    }

    // MARK: Zaznaczanie

    func items(_ s: Screen) -> [Item] { s == .apps ? appFiles : (groups[s] ?? []).flatMap(\.items) }
    func chosen(_ s: Screen) -> [Item] {
        var seen: Set<String> = []
        let marked = marks[s] ?? []
        return items(s).filter { $0.isSelectable && marked.contains($0.path) && seen.insert($0.path).inserted }
    }
    func toggle(_ item: Item) {
        guard item.isSelectable else { return }
        if selected.remove(item.path) == nil { selected.insert(item.path) }
    }
    func set(_ item: Item, _ on: Bool) {
        guard item.isSelectable else { return }
        if on { selected.insert(item.path) } else { selected.remove(item.path) }
    }
    /// Zbiorczo zaznaczamy tylko pewne. Resztki to wyjątek: tam grupa jest jednym programem.
    func bulk(_ g: Batch, _ s: Screen) -> [Item] {
        let sure = g.items.filter { $0.confidence == .sure }
        return s == .leftovers || sure.isEmpty ? g.items.filter(\.isSelectable) : sure
    }

    // MARK: Usuwanie

    func review(_ s: Screen) {
        let items = chosen(s)
        guard !items.isEmpty, !(s == .apps && appIsRunning) else { return }
        let open = items.filter { !users(of: $0).isEmpty }
        if !open.isEmpty { toClose = CloseQuestion(screen: s, items: open, names: Set(open.compactMap(\.owner)).map { (FS.name($0) as NSString).deletingPathExtension }.sorted()); return }
        pending = Pending(items: items, origin: s, app: s == .apps ? app : nil)
    }

    struct CloseQuestion: Identifiable { let id = UUID(); let screen: Screen; let items: [Item]; let names: [String] }

    /// Otwarte programy, do których należą te dane. Steam i podobne trzymają właściwy program w swoich danych.
    private func users(of i: Item) -> [NSRunningApplication] {
        guard !env.isTest, let owner = i.owner else { return [] }
        return NSWorkspace.shared.runningApplications.filter { a in a.bundleURL.map { u in [owner, i.path].contains { FS.isInside(u.path, $0) || u.path == $0 } } ?? false }
    }

    func closeAndReview(_ q: CloseQuestion) {
        q.items.flatMap(users).forEach { $0.terminate() }
        Task {
            // Program może jeszcze pytać o zapisanie pracy. Jeśli zostanie otwarty, pytanie wróci.
            for _ in 0..<50 where !q.items.flatMap(users).isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            if section == q.screen { review(q.screen) }
        }
    }

    func confirm(_ p: Pending, _ mode: Mode) {
        guard p.step == .review else { return }
        p.mode = mode
        run(p, p.items)
    }

    /// Jeszcze raz to, co zatrzymało się na haśle.
    func retry(_ p: Pending) { if p.step == .done { run(p, p.waiting) } }

    private func run(_ p: Pending, _ items: [Item]) {
        p.start()
        let remover = Remover(env: env), mode = p.mode
        Task {
            let new = await Task.detached(priority: .userInitiated) {
                remover.remove(items, mode: mode, asking: { a in Task { @MainActor in if p.step == .working { p.asking = a } } },
                               progress: { n in Task { @MainActor in p.progress = n } })
            }.value
            let changed = Dictionary(new.map { ($0.item.path, $0) }, uniquingKeysWith: { $1 })
            refreshOverview()
            await p.finish(p.outcomes.isEmpty ? new : p.outcomes.map { changed[$0.item.path] ?? $0 })
        }
    }

    func close(_ p: Pending) {
        pending = nil
        guard p.step == .done else { return }
        marks[p.origin, default: []].subtract(p.items.map(\.path))
        if p.origin == .apps { if let a = p.app, !FS.exists(a.path) { app = nil }; apps = apps.filter { FS.exists($0.path) } }
        // Ten sam plik mógł być też na innych listach, więc policzą się od nowa.
        for s in Array(groups.keys) where s != p.origin { groups[s] = nil }
        scan(p.origin)
    }

    // MARK: Działający program

    private var runningCopies: [NSRunningApplication] {
        app.map { copies(of: $0.path) } ?? []
    }
    func refreshRunning() { appIsRunning = !runningCopies.isEmpty }
    func quitApp() {
        runningCopies.forEach { $0.terminate() }
        Task {
            for _ in 0..<20 where appIsRunning { try? await Task.sleep(for: .milliseconds(300)); refreshRunning() }
        }
    }

    // MARK: Historia

    func canRestore(_ e: Journal.Entry) -> Bool { Remover(env: env).journal.canRestore(e) }
    func restore(_ entries: [Journal.Entry]) {
        let remover = Remover(env: env)
        Task {
            let errors = await Task.detached(priority: .userInitiated) { remover.restore(entries) }.value
            historyError = errors.isEmpty ? nil : errors.joined(separator: "\n")
            history = Journal.load(env)
            groups = [:]
            apps = []
        }
    }
    func clearHistory(keepingTrash: Bool) {
        let journal = Remover(env: env).journal
        Task {
            await Task.detached(priority: .userInitiated) { journal.clear(keepingTrash: keepingTrash) }.value
            history = Journal.load(env)
            refreshOverview()
        }
    }
    /// Historia podzielona na pojedyncze operacje, od najnowszej.
    var operations: [(id: UUID, entries: [Journal.Entry])] {
        var order: [UUID] = [], map: [UUID: [Journal.Entry]] = [:]
        for e in history { if map[e.operation] == nil { order.append(e.operation) }; map[e.operation, default: []].append(e) }
        return order.map { ($0, map[$0]!) }
    }
    func short(_ p: String) -> String {
        for (dir, label) in [(env.temp, "T"), (env.cache, "C")] where p.hasPrefix(dir + "/") { return "/var/folders/…/\(label)" + p.dropFirst(dir.count) }
        if p.hasPrefix(env.home + "/") { return "~" + p.dropFirst(env.home.count) }
        return String(p.dropFirst(env.root.count))
    }
    func openTrash() { NSWorkspace.shared.open(URL(fileURLWithPath: env.trash)) }
}

extension Journal {
    static func load(_ env: Env) -> [Entry] { Remover(env: env).journal.visible() }
}
