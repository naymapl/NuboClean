import Foundation

extension DiskScanner {
    /// Największe rzeczy w miejscach, do których się zwykle nie zagląda. Mówi, czyje są
    /// i kiedy ostatnio coś się w nich zmieniło. Nic nie jest zaznaczone z góry.
    public func explore(in inventory: Inventory) -> [Batch] {
        let lib = env.library, limit: Int64 = env.isTest ? 60_000 : 50_000_000
        var closed: Set<String> = ["Containers", "Group Containers"]
        if fullAccess { closed = [] }

        // Dane programów
        var data: [Item?] = []
        for root in [lib + "/Application Support", lib + "/Containers", lib + "/Group Containers", env.system("/Library/Application Support"),
                     env.system("/Users/Shared"), env.system("/Users/Shared/Library/Application Support")] where !closed.contains(FS.name(root)) {
            for name in FS.list(root) where !Guardian.isApple(name) && name != "Library" && !Guardian.isRelocated(name) {
                let lower = name.lowercased()
                // Do danych systemowych nie zaglądamy, chyba że umiemy je objaśnić (np. kopie iPhone'a).
                if Guardian.systemNames.contains(lower), !(fullAccess && lower == "mobilesync") { continue }
                data.append(describe(root + "/" + name, .leftover, inventory))
            }
        }

        // Ukryte foldery w katalogu domowym
        let hidden = FS.list(env.home).filter { $0.hasPrefix(".") && ![".Trash", ".cache"].contains($0) && FS.isDirectory(env.home + "/" + $0) }
            .map { describe(env.home + "/" + $0, .hidden, inventory) }

        // Tymczasowe i podręczne
        let volatile = FS.list(env.temp).filter { !Guardian.isApple($0) && !Guardian.systemTemp.contains($0.lowercased()) }.map { describe(env.temp + "/" + $0, .temp, inventory) }
            + FS.list(env.cache).filter { !Guardian.isApple($0) }.map { describe(env.cache + "/" + $0, .cache, inventory) }
            + FS.list(lib + "/Caches").filter { !Guardian.isApple($0) && !Guardian.systemCaches.contains($0.lowercased()) }.map { describe(lib + "/Caches/" + $0, .cache, inventory) }

        // Poza katalogiem domowym i duże foldery narzędzi
        let elsewhere = [env.system("/opt/local"), env.system("/opt/homebrew"), env.system("/usr/local"), lib + "/Developer", env.system("/Library/Developer")]
            .map { describe($0, $0.hasSuffix("/opt/local") ? .packageManager : .leftover, inventory) }

        // To, czego nie wolno ruszyć, idzie na koniec, w jedno miejsce.
        var closedItems: [Item] = []
        func open(_ items: [Item?]) -> [Item] {
            let all = finish(items, limit)
            closedItems += all.filter { !$0.isSelectable }
            return all.filter(\.isSelectable)
        }
        let groups = [
            Batch(id: "data", title: L("Dane programów"), note: L("Bez nich program zacznie od nowa."), items: open(data)),
            Batch(id: "hidden", title: L("Ukryte foldery"), note: L("Foldery z kropką w katalogu domowym. Finder ich nie pokazuje."), items: open(hidden)),
            Batch(id: "volatile", title: L("Tymczasowe i podręczne"), note: L("Programy odtworzą te pliki same."), items: open(volatile)),
            Batch(id: "elsewhere", title: L("Narzędzia"), note: L("Zainstalowane poza folderem Aplikacje."), items: open(elsewhere)),
        ]
        let last = Batch(id: "protected", title: L("Chronione"), note: L("Tylko do obejrzenia. Przy każdym folderze jest powód."), items: closedItems.sorted { $0.size.total > $1.size.total })
        return (groups + [last]).filter { !$0.items.isEmpty }
    }

    private func finish(_ items: [Item?], _ limit: Int64) -> [Item] {
        factory.measured(items.compactMap { $0 }, minimum: limit).filter { $0.size.total >= limit }
    }

    private func describe(_ path: String, _ kind: Kind, _ inventory: Inventory) -> Item? {
        let name = FS.name(path), owner = Names.owner(name), plain = Names.plain(owner.id), volatile = kind == .temp || kind == .cache
        let note = volatile && !["clang", "homebrew"].contains(name.lowercased()) ? nil : Known.note(name)
        guard var item = factory.make(path, kind, .unsure) else { return nil }
        let blocked = item.confidence != .locked ? nil : guardian.holdsSaves(path) ? L("Są tu zapisy gry. Usuniesz ją w zakładce Odinstaluj") : item.reason

        if let app = inventory.app(named: name) {
            let title = (FS.name(app) as NSString).deletingPathExtension
            let isOpen = running.uses(name) || running.uses(title)
            item.reason = [L("Należy do: \(title)"), note, blocked, isOpen && blocked == nil ? L("Program działa") : nil].compactMap { $0 }.joined(separator: ". ")
            // Wolno, ale świadomie: przy usuwaniu mówimy, który program zacznie od nowa, a działający trzeba najpierw zamknąć.
            if blocked == nil, kind == .leftover || kind == .hidden { item.owner = app }
        } else {
            let alike = inventory.names.first { $0.key.count >= 5 && plain.count >= 5 && ($0.key.hasPrefix(plain) || plain.hasPrefix($0.key)) }?.value
            let inner = inventory.apps.first { $0.isHidden && FS.isInside($0.path, path) }
            item.reason = blocked.map { why in note.map { "\($0). \(why)" } ?? why } ?? note ?? inner.map { L("W środku jest ukryty program: \($0.name)") }
                ?? inventory.best(alike).map { L("Podobna nazwa do \(FS.name($0))") } ?? L("Nie wiadomo, do czego należy")
            // Nie wiadomo, który to program, więc nie ma jak go zamknąć.
            if blocked == nil, running.uses(name) { item.confidence = .locked; item.reason += ". " + L("Program działa") }
        }
        if blocked != nil { item.confidence = .locked }
        return item
    }
}

extension Inventory {
    /// Najpierw programy widoczne w Aplikacjach, potem pomocnicy z innych miejsc.
    func best(_ paths: Set<String>?) -> String? {
        guard let paths else { return nil }
        let visible = Set(apps.filter { !$0.isHidden }.map(\.path))
        return paths.filter(visible.contains).sorted().first ?? paths.sorted().first
    }
    /// Program, do którego należy folder o tej nazwie.
    func app(named folder: String) -> String? {
        let owner = Names.owner(folder)
        return (Names.isIdentifier(owner.id) ? best(owners(of: owner.id)?.apps) : nil) ?? best(names[Names.plain(owner.id)])
    }
}
