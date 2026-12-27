import Foundation

extension DiskScanner {
    /// Pojedyncze duże pliki. Zaznaczyć można tylko własne pliki spoza chronionych folderów; reszta jest do obejrzenia.
    /// Pliki, które są tylko w iCloud, nie zajmują miejsca na dysku, a usunięcie skasowałoby je na wszystkich urządzeniach, więc ich tu nie ma.
    public func bigFiles(in inventory: Inventory) -> [Batch] {
        let limit: Int64 = env.isTest ? 1_500_000 : 100_000_000
        let personal: Set<String> = ["Documents", "Desktop", "Pictures", "Movies", "Music", "Public"]
        var roots = FS.list(env.home).filter { ![".Trash", "Library", "Applications"].contains($0) }
        // Bez pełnego dostępu macOS pytałby o każdy z tych folderów osobno.
        if !fullAccess { roots.removeAll(where: personal.contains) }
        var folders = roots.map { env.home + "/" + $0 }
        for name in FS.list(env.library) where fullAccess || !["Containers", "Group Containers", "Mobile Documents", "CloudStorage", "Mail", "Messages", "Safari", "Photos", "Calendars", "Reminders", "Accounts"].contains(name) {
            // Największy folder dzielimy, żeby kilka wątków miało co robić.
            if name == "Application Support" { folders += FS.list(env.library + "/" + name).map { env.library + "/" + name + "/" + $0 } } else { folders.append(env.library + "/" + name) }
        }
        folders += [env.system("/Users/Shared"), env.system("/Library/Application Support")]

        let box = Box([UInt64: String]()), all = folders
        DispatchQueue.concurrentPerform(iterations: all.count) { i in
            let found = Self.walk(all[i], over: limit, home: env.home, library: env.library)
            // Ten sam plik pod dwiema nazwami liczymy raz.
            box.lock.withLock { for (id, path) in found where box.value[id].map({ path < $0 }) ?? true { box.value[id] = path } }
        }

        var own: [Item] = [], documents: [Item] = [], data: [Item] = []
        for path in box.value.values {
            guard var item = factory.make(path, .bigFile) else { continue }
            let inside = FS.isInside(path, env.home) && !FS.isInside(path, env.library) ? path.dropFirst(env.home.count + 1).split(separator: "/").map(String.init) : []
            let place = "~" + FS.parent(path).dropFirst(env.home.count)
            if let first = inside.first, !first.hasPrefix(".") {
                if item.confidence != .locked { item.reason = place; own.append(item) }
                else { item.reason = place + (FS.isDirectory(path) ? L(" · paczka z wieloma plikami") : ""); documents.append(item) }
            } else {
                item.confidence = .locked
                item.reason = owner(of: path, inventory)
                data.append(item)
            }
        }
        return [
            Batch(id: "files-own", title: L("Twoje pliki"), note: L("Pobrane i inne foldery w katalogu domowym."), items: factory.measured(own)),
            Batch(id: "files-documents", title: L("Dokumenty, zdjęcia i filmy"), note: L("Tylko do obejrzenia. Jeśli coś jest zbędne, usuń to w Finderze."), items: factory.measured(documents)),
            Batch(id: "files-data", title: L("Pliki programów"), note: L("Tylko do obejrzenia. Dane całego programu usuniesz w Folderach."), items: factory.measured(data)),
        ].filter { !$0.items.isEmpty }
    }

    /// Mówi, w czyich danych leży plik.
    private func owner(of path: String, _ inventory: Inventory) -> String {
        if FS.isInside(path, env.library + "/Mobile Documents") { return L("iCloud Drive. „Usuń pobrane” w Finderze zwolni miejsce, a plik zostanie w iCloud") }
        if FS.isInside(path, env.library + "/Metadata/CoreSpotlight") { return L("Część macOS: spis wyszukiwarki Spotlight") }
        for root in Guardian.vendorRoots(env) + [env.library + "/Containers", env.library + "/Group Containers"] where FS.isInside(path, root) {
            guard let name = path.dropFirst(root.count + 1).split(separator: "/").first.map(String.init) else { continue }
            if let app = inventory.app(named: name) { return L("Należy do: ") + (FS.name(app) as NSString).deletingPathExtension }
            return "W danych: " + name
        }
        if FS.isInside(path, env.home) { return "~" + FS.parent(path).dropFirst(env.home.count) }
        return String(FS.parent(path).dropFirst(env.root.count))
    }

    private static func walk(_ root: String, over limit: Int64, home: String, library: String) -> [(UInt64, String)] {
        // Samo zaglądanie nie może ściągać niczego z iCloud.
        let dataless: Int32 = 3, thread: Int32 = 1, off: Int32 = 1
        let before = getiopolicy_np(dataless, thread)
        setiopolicy_np(dataless, thread, off)
        defer { setiopolicy_np(dataless, thread, max(before, 0)) }

        guard let c = strdup(root) else { return [] }
        defer { free(c) }
        var argv: [UnsafeMutablePointer<CChar>?] = [c, nil], found: [(UInt64, String)] = []
        guard let tree = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return [] }
        defer { fts_close(tree) }
        // Paczki, np. maszyny wirtualne i biblioteki Zdjęć, to jeden element. W danych programów szukamy zwykłych plików.
        let whole = !FS.isInside(root, library) && FS.isInside(root, home) && !FS.name(root).hasPrefix(".")
        while let e = fts_read(tree) {
            guard let s = e.pointee.fts_statp?.pointee else { continue }
            switch Int32(e.pointee.fts_info) {
            case FTS_D:
                if s.st_flags & FS.dataless != 0 { fts_set(tree, e, FTS_SKIP); continue }
                guard whole else { continue }
                let path = String(cString: e.pointee.fts_path)
                // Foldery po budowaniu są w całości w Zbędnych plikach. Jeden plik ze środka zepsułby projekt.
                if Guardian.isBuildFolder(path) { fts_set(tree, e, FTS_SKIP); continue }
                guard FS.isPackage(path) else { continue }
                fts_set(tree, e, FTS_SKIP)
                // Programy są w Odinstaluj.
                if !path.lowercased().hasSuffix(".app"), Size.measure(path).total >= limit { found.append((s.st_ino, path)) }
            case FTS_F:
                if Int64(s.st_blocks) * 512 >= limit { found.append((s.st_ino, String(cString: e.pointee.fts_path))) }
            default: break
            }
        }
        return found
    }
}
