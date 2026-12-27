import Foundation

public enum Mode: String, Codable, Sendable { case trash, permanent }

public struct Outcome: Sendable {
    public enum Status: Sendable, Equatable {
        case trashed(String)
        case deleted
        case needsAdmin
        case skipped(String)
        case failed(String)
    }
    public let item: Item
    public let status: Status
    public var isDone: Bool { switch status { case .trashed, .deleted: true; default: false } }
}

/// Jedyne miejsce w projekcie, które coś usuwa.
public struct Remover: Sendable {
    let env: Env
    let guardian: Guardian
    public let journal: Journal
    let admin: Admin

    public init(env: Env, admin: Admin? = nil) {
        self.env = env
        self.admin = admin ?? (env.isTest ? .unprivileged : .system)
        guardian = Guardian(env: env)
        journal = Journal(env: env)
    }

    public static let waits = L("Czeka na usunięcie programu")

    /// Lista ma pochodzić z podglądu zatwierdzonego przez użytkownika. Gdy zaczyna się od
    /// programu, a jego nie uda się ruszyć, dane programu zostają na miejscu.
    /// O hasło, gdy jest potrzebne, macOS pyta raz; `asking` mówi, kiedy jego okno jest otwarte.
    public func remove(_ items: [Item], mode: Mode, asking: @Sendable (Bool) -> Void = { _ in }, progress: @Sendable (Int) -> Void = { _ in }) -> [Outcome] {
        var done: [String: Outcome.Status] = [:], rest = items[...]
        func finish() -> [Outcome] {
            let outcomes = items.map { Outcome(item: $0, status: done[$0.path] ?? .skipped(L("Pominięto"))) }
            journal.add(outcomes)
            return outcomes
        }
        func succeeded(_ i: Item) -> Bool { Outcome(item: i, status: done[i.path] ?? .needsAdmin).isDone }
        func leave(_ why: String) { for i in rest where done[i.path] == nil { done[i.path] = .skipped(why) } }

        // 1. Program najpierw, jeśli nie trzeba do niego hasła.
        let app = items.first.flatMap { $0.kind == .app ? $0 : nil }
        if let app {
            if let why = refusal(app) { done[app.path] = why } else if !needsAdmin(app, mode) { done[app.path] = take(app, mode) }
            if done[app.path] != nil {
                rest = rest.dropFirst()
                progress(1)
                if !succeeded(app) { leave(L("Program nie został usunięty, więc jego dane zostają")); return finish() }
            }
        }
        // 2. Wszystko, co wymaga hasła, za jednym razem.
        let locked = rest.filter { refusal($0) == nil && needsAdmin($0, mode) }
        if !locked.isEmpty {
            asking(true)
            done.merge(removeAsAdmin(locked, mode)) { $1 }
            asking(false)
            progress(done.count)
            if let app, !succeeded(app) {
                leave(done[app.path] == .needsAdmin ? Self.waits : L("Program nie został usunięty, więc jego dane zostają"))
                return finish()
            }
        }
        // 3. Reszta.
        for i in rest where done[i.path] == nil {
            done[i.path] = refusal(i) ?? take(i, mode)
            progress(done.count)
        }
        return finish()
    }

    /// Od skanowania mogło się coś zmienić: pytamy strażnika jeszcze raz i porównujemy numer pliku.
    private func refusal(_ item: Item) -> Outcome.Status? {
        guard let now = FS.info(item.path) else { return .skipped(L("Już go nie ma")) }
        guard now.inode == item.inode, now.device == item.device else { return .skipped(L("Zmienił się od czasu skanowania. Przeskanuj ponownie")) }
        guard item.isSelectable else { return .skipped(item.reason) }
        if case .blocked(let why) = guardian.check(item.path, item.kind) { return .skipped(why) }
        return nil
    }

    /// Przy trwałym usuwaniu liczy się też to, co jest w środku.
    private func needsAdmin(_ item: Item, _ mode: Mode) -> Bool {
        !item.contentsOnly && (FS.needsAdmin(item.path) || mode == .permanent && FS.holdsForeign(item.path))
    }

    private func removeAsAdmin(_ items: [Item], _ mode: Mode) -> [String: Outcome.Status] {
        var targets: [String: String] = [:], used: Set<String> = [], moves: [Admin.Move] = []
        if mode == .trash { try? FileManager.default.createDirectory(atPath: env.trash, withIntermediateDirectories: true) }
        let bin = FS.real(env.trash) ?? env.trash
        for i in items {
            guard let dir = FS.real(FS.parent(i.path)) else { continue }
            if mode == .trash {
                let name = FS.name(i.path) as NSString, ext = name.pathExtension.isEmpty ? "" : "." + name.pathExtension
                var target = bin + "/" + (name as String), n = 2
                while FS.exists(target) || used.contains(target.lowercased()) { target = bin + "/" + name.deletingPathExtension + " \(n)" + ext; n += 1 }
                used.insert(target.lowercased())
                targets[i.path] = target
            }
            moves.append(Admin.Move(path: dir + "/" + FS.name(i.path), id: "\(i.device):\(i.inode)", target: targets[i.path]))
        }
        let what = items.count == 1 ? "„\(FS.name(items[0].path))”" : L("pliki chronione hasłem (\(items.count)), w tym „\(FS.name(items[0].path))”")
        let result = admin.perform(moves, prompt: mode == .trash ? L("NuboClean chce przenieść do Kosza \(what).") : L("NuboClean chce trwale usunąć \(what)."), mustFirst: items[0].kind == .app)
        return Dictionary(items.map { i in
            // Wierzymy temu, co widać na dysku, a nie temu, co powiedział skrypt.
            if !FS.exists(i.path) { return (i.path, targets[i.path].map { .trashed($0) } ?? .deleted) }
            switch result {
            case .cancelled: return (i.path, .needsAdmin)
            case .failed(let why): return (i.path, .failed(why))
            case .finished: return (i.path, .failed(L("macOS odmówił dostępu mimo hasła")))
            }
        }, uniquingKeysWith: { $1 })
    }

    private func take(_ item: Item, _ mode: Mode) -> Outcome.Status {
        if item.contentsOnly {
            var last: Outcome.Status = .skipped(L("Folder jest już pusty"))
            var problem: Outcome.Status?
            for name in FS.list(item.path) {
                let child = item.path + "/" + name
                guard let i = FS.info(child), !i.isLink else { continue }
                let s = take(child, mode)
                if case .failed = s { problem = s } else { last = s }
            }
            return problem ?? last
        }
        if item.kind == .appFile || item.kind == .leftover, FS.parent(item.path) == env.library + "/LaunchAgents" { unload(item.path) }
        return take(item.path, mode)
    }

    private func take(_ path: String, _ mode: Mode) -> Outcome.Status {
        do {
            switch mode {
            case .permanent:
                try FileManager.default.removeItem(atPath: path)
                return .deleted
            case .trash where env.isTest:
                try FileManager.default.createDirectory(atPath: env.trash, withIntermediateDirectories: true)
                var target = env.trash + "/" + FS.name(path), n = 2
                while FS.exists(target) { target = env.trash + "/" + FS.name(path) + " \(n)"; n += 1 }
                try FileManager.default.moveItem(atPath: path, toPath: target)
                return .trashed(target)
            case .trash:
                var result: NSURL?
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &result)
                return .trashed(result?.path ?? "")
            }
        } catch {
            let e = error as NSError
            let under = e.userInfo[NSUnderlyingErrorKey] as? NSError
            let denied = [NSFileWriteNoPermissionError, NSFileReadNoPermissionError].contains(e.code) || [Int(EPERM), Int(EACCES)].contains(under?.code ?? 0)
            guard denied else { return .failed(e.localizedDescription) }
            return .failed(L("macOS odmówił dostępu. Włącz NuboClean w Pełnym dostępie do dysku i spróbuj ponownie"))
        }
    }

    private func unload(_ plist: String) {
        guard !env.isTest, let label = NSDictionary(contentsOfFile: plist)?["Label"] as? String else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = ["bootout", "gui/\(getuid())/\(label)"]
        p.standardError = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        if (try? p.run()) != nil { p.waitUntilExit() }
    }

    // MARK: - Przywracanie

    /// Odkłada rzeczy z Kosza na miejsce i zwraca opisy błędów. O hasło pyta najwyżej raz.
    public func restore(_ entries: [Journal.Entry]) -> [String] {
        var errors: [String] = [], locked: [(entry: Journal.Entry, move: Admin.Move)] = []
        for e in entries where journal.canRestore(e) {
            guard let t = e.trash, let i = FS.info(t), FS.isInside(t, env.trash) else { continue }
            let up = FS.parent(e.path)
            if FS.exists(up) && access(up, W_OK) != 0 || i.isDirectory && i.owner != getuid() && access(t, W_OK) != 0 {
                // Z uprawnieniami administratora wraca tylko to, co i tak do niego należało, i tylko w zwykłe miejsce.
                guard i.owner != getuid() || env.isTest, let bin = FS.real(FS.parent(t)), let home = FS.real(up), FS.key(home) == FS.key(up) else {
                    errors.append(L("\(FS.name(e.path)): przeciągnij go z Kosza w Finderze")); continue
                }
                locked.append((e, Admin.Move(path: bin + "/" + FS.name(t), id: "\(i.device):\(i.inode)", target: home + "/" + FS.name(e.path))))
            } else if let why = journal.restore(e) { errors.append("\(FS.name(e.path)): \(why)") }
        }
        guard !locked.isEmpty else { return errors }
        let result = admin.perform(locked.map(\.move), prompt: locked.count > 1 ? L("NuboClean chce przywrócić z Kosza „\(FS.name(locked[0].entry.path))” i inne pliki (\(locked.count - 1)).") : L("NuboClean chce przywrócić z Kosza „\(FS.name(locked[0].entry.path))”."), mustFirst: false)
        for (e, _) in locked {
            if FS.exists(e.path) { journal.markRestored(e) } else if result != .cancelled { errors.append(L("\(FS.name(e.path)): macOS nie pozwolił go przywrócić")) }
        }
        return errors
    }
}

/// Dziennik operacji: co, skąd i kiedy. Pozwala odłożyć rzeczy z Kosza na miejsce.
public struct Journal: Sendable {
    public struct Entry: Codable, Identifiable, Sendable, Hashable {
        public var id = UUID()
        public let date: Date
        public let path: String
        public let bytes: Int64
        /// Miejsce w Koszu; nil po trwałym usunięciu, puste, gdy przeniósł Finder.
        public let trash: String?
        /// Wspólny numer rzeczy usuniętych jednym kliknięciem.
        public let operation: UUID
        public var restored = false
        /// Ile miejsca to naprawdę zwalnia; mniej niż `bytes`, gdy plik dzieli je z kopią APFS.
        public var frees: Int64?
        /// Znikło już z Kosza, więc miejsce jest odzyskane.
        public var gone: Bool?
        /// Wyczyszczone z historii, ale jeszcze w Koszu. Zostaje do jego opróżnienia, żeby licznik odzyskanego miejsca się zgadzał.
        public var hidden: Bool?
        /// Ta część miała na dysku drugą kopię i nie zajmowała osobnego miejsca.
        public var copies: Int64 { Size.isShared(bytes, frees ?? bytes) ? bytes - (frees ?? bytes) : 0 }
    }

    /// Podsumowanie na ekran startowy.
    public struct Savings: Codable, Sendable, Equatable {
        public var freed: Int64 = 0, inTrash: Int64 = 0, count = 0
        /// Usunięte kopie, które nie zajmowały osobnego miejsca. Opcjonalne, bo starszy plik z sumą tego nie ma.
        public var copies: Int64?
        public init() {}
    }

    let env: Env
    private var file: String { env.data + "/historia.json" }
    /// Suma wpisów, które wypadły z historii, żeby licznik nie malał.
    private var olderFile: String { env.data + "/suma.json" }
    private static let lock = NSLock()
    private static let limit = 2000

    public func entries() -> [Entry] {
        guard let d = FileManager.default.contents(atPath: file) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: d)) ?? []
    }

    /// To, co widać na liście.
    public func visible() -> [Entry] { entries().filter { $0.hidden != true } }

    /// Czyści listę. Plików w Koszu nie rusza, a suma odzyskanego miejsca zostaje.
    /// Z `keepingTrash` zostają wpisy, które da się jeszcze przywrócić.
    public func clear(keepingTrash: Bool) {
        _ = savings()   // najpierw sprawdza, czego nie ma już w Koszu
        Self.lock.withLock {
            var left: [Entry] = [], done: [Entry] = []
            for var e in entries() where !e.restored {
                guard e.trash != nil, e.gone != true else { done.append(e); continue }
                if !keepingTrash || !canRestore(e) { e.hidden = true }
                left.append(e)
            }
            if fold(done) { save(left) }
        }
    }

    /// Dolicza wpisy, które znikają z listy, do stałej sumy.
    private func fold(_ list: [Entry]) -> Bool {
        guard !list.isEmpty else { return true }
        var s = older()
        for e in list { s.freed += e.frees ?? e.bytes; s.count += 1; s.copies = (s.copies ?? 0) + e.copies }
        return (try? JSONEncoder().encode(s).write(to: URL(fileURLWithPath: olderFile), options: .atomic)) != nil
    }

    func add(_ outcomes: [Outcome]) {
        let operation = UUID()
        var new = outcomes.compactMap { o -> Entry? in
            switch o.status {
            case .trashed(let to): Entry(date: Date(), path: o.item.path, bytes: o.item.size.total, trash: o.item.contentsOnly ? "" : to, operation: operation, frees: o.item.size.frees)
            case .deleted: Entry(date: Date(), path: o.item.path, bytes: o.item.size.total, trash: nil, operation: operation, frees: o.item.size.frees)
            default: nil
            }
        }
        guard !new.isEmpty else { return }
        let sizes = outcomes.filter(\.isDone).map(\.item.size)
        // Gdy znikły obie kopie APFS, wróciło też miejsce, które dzieliły. Dopisujemy je największej rzeczy.
        let extra = Size.frees(of: sizes) - new.reduce(0) { $0 + ($1.frees ?? 0) }
        if extra > 0, let i = new.indices.max(by: { new[$0].bytes < new[$1].bytes }) { new[i].frees = (new[i].frees ?? 0) + extra }
        Self.lock.withLock {
            var old = entries()
            // Druga kopia mogła trafić do Kosza wcześniej, osobno. Miejsce wróci razem z nią, po opróżnieniu.
            for i in old.indices where !old[i].restored && old[i].gone != true && old[i].copies > 0 {
                guard let t = old[i].trash, !t.isEmpty, FS.exists(t) else { continue }
                let earlier = Size.measure(t), more = Size.frees(of: sizes + [earlier]) - Size.frees(of: sizes) - earlier.frees
                if more > 0 { old[i].frees = min((old[i].frees ?? 0) + more, old[i].bytes) }
            }
            let all = new + old
            save(Array(all.prefix(Self.limit)))
            let dropped = all.dropFirst(Self.limit).filter { !$0.restored }
            _ = fold(Array(dropped))
        }
    }

    private func older() -> Savings {
        FileManager.default.contents(atPath: olderFile).flatMap { try? JSONDecoder().decode(Savings.self, from: $0) } ?? Savings()
    }

    /// Liczy odzyskane miejsce. To, co leży jeszcze w Koszu, liczy osobno, a przywróconych nie liczy wcale.
    public func savings() -> Savings {
        Self.lock.withLock {
            var list = entries(), sum = older(), changed = false
            let bin = try? FileManager.default.contentsOfDirectory(atPath: env.trash)
            let isEmpty = bin?.allSatisfy { $0 == ".DS_Store" || $0 == ".localized" } ?? false
            for i in list.indices where !list[i].restored {
                if let t = list[i].trash, list[i].gone != true {
                    // Bez dostępu do Kosza nie wiadomo, czy go opróżniono: wtedy uznajemy, że nadal tam jest.
                    let gone = bin != nil && (t.isEmpty ? isEmpty : !FS.exists(t))
                    guard gone else { sum.inTrash += list[i].frees ?? list[i].bytes; continue }
                    list[i].gone = true
                    changed = true
                }
                sum.freed += list[i].frees ?? list[i].bytes
                sum.count += 1
                if list[i].copies > 0 { sum.copies = (sum.copies ?? 0) + list[i].copies }
            }
            if changed {
                let isOver = { (e: Entry) in e.hidden == true && e.gone == true }
                if fold(list.filter(isOver)) { list.removeAll(where: isOver) }
                save(list)
            }
            return sum
        }
    }

    private func save(_ list: [Entry]) {
        try? FileManager.default.createDirectory(atPath: env.data, withIntermediateDirectories: true)
        try? JSONEncoder().encode(list).write(to: URL(fileURLWithPath: file), options: .atomic)
    }

    public func canRestore(_ e: Entry) -> Bool {
        guard let t = e.trash, !t.isEmpty, !e.restored else { return false }
        return FS.exists(t) && !FS.exists(e.path)
    }

    /// Zwraca opis błędu albo nil.
    public func restore(_ e: Entry) -> String? {
        guard let t = e.trash, !t.isEmpty, FS.isInside(t, env.trash) else { return L("Tego elementu nie da się już przywrócić") }
        guard FS.exists(t) else { return L("Nie ma go w Koszu") }
        guard !FS.exists(e.path) else { return L("W tym miejscu jest już nowszy plik") }
        do {
            try FileManager.default.createDirectory(atPath: FS.parent(e.path), withIntermediateDirectories: true)
            try FileManager.default.moveItem(atPath: t, toPath: e.path)
        } catch { return error.localizedDescription }
        markRestored(e)
        return nil
    }

    func markRestored(_ e: Entry) {
        Self.lock.withLock {
            var list = entries()
            if let i = list.firstIndex(where: { $0.id == e.id }) { list[i].restored = true }
            save(list)
        }
    }
}
