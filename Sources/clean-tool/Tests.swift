import Foundation
import CleanCore

func runTests() -> Int32 {
    var failures = 0, count = 0
    func expect(_ ok: Bool, _ what: String) { count += 1; if !ok { failures += 1; print("BŁĄD: \(what)") } }
    let base = NSTemporaryDirectory() + "nuboclean-test-" + UUID().uuidString
    defer { try? FileManager.default.removeItem(atPath: base) }
    guard let mac = try? FakeMac(at: base) else { print("Nie udało się przygotować plików"); return 1 }
    let env = mac.env, l = env.library, h = env.home
    let guardian = Guardian(env: env), scanner = DiskScanner(env: env, running: .none, fullAccess: true), remover = Remover(env: env)
    func blocked(_ p: String, _ k: Kind) -> Bool { guardian.check(p, k) != .allowed }

    // Środowisko testowe nie może wskazać prawdziwego dysku.
    expect(Env.test(root: "/") == nil && Env.test(root: NSHomeDirectory()) == nil, "Env.test odrzuca prawdziwy dysk")

    // Strażnik
    for k in [Kind.cache, .appCache, .log, .temp, .installer, .build, .app, .appFile, .leftover, .containerCache, .devCache, .relocated, .packageManager, .systemCache, .hidden] {
        for p in [h, l, h + "/.ssh", h + "/.ssh/id_ed25519", h + "/.Trash", h + "/.config", h + "/Documents", h + "/Documents/umowa.pdf", l + "/Keychains", l + "/Keychains/login.keychain-db", l + "/Application Support",
                  l + "/Application Support/Signal", l + "/Application Support/Signal/Code Cache", l + "/Application Support/pgr4", l + "/Application Support/pgr4/user",
                  l + "/Application Support/pgr4/user/zapis.sav", l + "/Caches", env.root, "/", "/etc", NSHomeDirectory() + "/Library/Caches", env.system("/Applications"),
                  l + "/Preferences/com.apple.finder.plist", l + "/Caches/../Keychains", l + "/Caches/com.pulapka", l + "/Caches/com.pulapka/klejnot", mac.outside + "/skarb"] {
            // Zapisy gry można zaznaczyć tylko przy jej odinstalowaniu.
            expect(blocked(p, k) == !(k == .appFile && p.hasSuffix("/pgr4/user")), "\(k) nie może ruszyć \(p)")
        }
    }
    expect(blocked(h + "/Projekty/inne/target", .build), "target bez Cargo.toml")
    expect(blocked(h + "/Documents/projekt/node_modules", .build), "node_modules w Dokumentach")
    expect(blocked(h + "/Downloads/zdjecie.jpg", .installer), "zdjęcie w Pobranych")
    expect(blocked(l + "/Application Support/Moje/Cache", .appCache), "folder Cache spoza Chromium")
    expect(!blocked(l + "/Caches/com.sam.cache", .cache), "zwykły cache dozwolony")

    // Skany
    let caches = scanner.caches().flatMap(\.items), cachePaths = Set(caches.map(\.path))
    expect(cachePaths.contains(l + "/Caches/com.sam.cache"), "znaleziony cache")
    expect(cachePaths.contains(l + "/Application Support/Przegladarka/Default/GPUCache"), "znaleziony cache Chromium")
    let pages = l + "/Application Support/Przegladarka/Default/Service Worker/"
    let offline = caches.first { $0.path == pages + "CacheStorage" }
    expect(offline.map { $0.isSelectable && $0.confidence == .unsure && !$0.preselected } == true, "pliki stron do zaznaczenia, domyślnie odznaczone")
    let web = l + "/Application Support/Przegladarka/Default/WebStorage"
    expect(caches.first { $0.path == web + "/7/CacheStorage" }.map { $0.isSelectable && $0.confidence == .unsure && !$0.preselected } == true, "pliki stron z WebStorage, domyślnie odznaczone")
    expect(!cachePaths.contains(web + "/8/CacheStorage"), "drobne pliki stron nie zaśmiecają listy")
    for p in [web, web + "/7", web + "/7/IndexedDB", web + "/abc/CacheStorage", l + "/Application Support/Moje/WebStorage/7/CacheStorage",
              pages + "Database", pages + "ScriptCache", l + "/Application Support/Przegladarka/Default/Service Worker", l + "/Application Support/Przegladarka/Default/IndexedDB",
              l + "/Application Support/Moje/Service Worker/CacheStorage", l + "/Application Support/Signal/Service Worker/CacheStorage"] {
        expect(blocked(p, .appCache) && !cachePaths.contains(p), "to nie jest cache do usunięcia: \(p)")
    }
    expect(cachePaths.contains(l + "/Containers/com.piaskownica/Data/Library/Caches"), "znaleziony cache kontenera")
    expect(!cachePaths.contains { $0.contains("Signal") || $0.contains("pulapka") || $0.contains("Moje") }, "cache bez Signala i pułapek")
    let junk = scanner.junk(), junkItems = junk.flatMap(\.items)
    expect(junkItems.contains { $0.path.hasSuffix("Instalator.dmg") && !$0.preselected }, "instalator niezaznaczony")
    expect(junkItems.contains { $0.path == h + "/Projekty/web/node_modules" && !$0.preselected }, "node_modules niezaznaczone")
    expect(!junkItems.contains { $0.path.contains("Documents") || $0.path.contains("/target") }, "śmieci bez Dokumentów")
    expect(junkItems.first { $0.path.hasSuffix("com.stary.temp") }?.preselected == true, "stary temp zaznaczony")
    expect(junkItems.first { $0.path.hasSuffix("com.nowy.temp") }?.preselected == false, "nowy temp niezaznaczony")
    let busy = DiskScanner(env: env, running: Running(ids: ["com.sam.cache"], names: []), fullAccess: true)
    expect(busy.caches().flatMap(\.items).first { $0.title == "com.sam.cache" }?.preselected == false, "cache działającego programu niezaznaczony")

    // Inwentarz
    let inventory = Inventory.load(env)
    expect(inventory.apps.count == 6, "sześć programów, jest \(inventory.apps.count)")
    expect(inventory.apps.first { $0.name == "Ukryty" }?.isHidden == true, "ukryty program wykryty")
    for a in inventory.apps { expect(scanner.files(of: a, in: inventory).allSatisfy { $0.confidence == .sure || !$0.preselected }, "niepewne pliki programu niezaznaczone: \(a.name)") }
    let editor = inventory.apps.first { $0.name == "Testowy Edytor" }!
    let files = scanner.files(of: editor, in: inventory)
    func state(_ suffix: String) -> Item? { files.first { $0.path.hasSuffix(suffix) } }
    expect(files.first?.kind == .app, "program pierwszy")
    for s in ["Application Support/pl.test.edytor", "Caches/pl.test.edytor", "Preferences/pl.test.edytor.plist", "456789ABCDEF.plist", "pl.test.edytor.podglad",
              "pl.test.edytor.savedState", "LaunchAgents/pl.test.start.plist", "com.apple.WebKit.GPU+pl.test.edytor", "pl.test.edytor-updater", "dokladnie36znakow.abc"] {
        expect(state(s)?.confidence == .sure && state(s)?.preselected == true, "pewny plik programu: \(s)")
    }
    for s in ["Application Support/Testowy Edytor", "101010.ips"] { expect(state(s)?.confidence == .unsure && state(s)?.preselected == false, "niepewny: \(s)") }
    expect(state("pl.test.edytorek.plist") == nil && state("pl.test.drugi.plist") == nil, "cudze pliki pominięte")
    expect("pl.test.edytor.dokladnie36znakow.abc".count == 36, "nazwa ma 36 znaków")
    expect(state("pl.test.edytor-pro")?.preselected == false, "inna wersja programu niezaznaczona")
    expect(state("receipts/pl.test.edytor.bom").map { $0.confidence == .sure && !$0.preselected } == true && state("pl.test.drugi.bom") == nil, "spis po instalatorze widoczny, bez pytania o hasło")
    expect(state("pl.cudzy.program") == nil, "cudza pamięć WebKit pominięta")
    // Programy Apple
    let xcode = scanner.files(of: inventory.apps.first { $0.name == "Xcode" }!, in: inventory)
    func inXcode(_ s: String) -> Item? { xcode.first { $0.path.hasSuffix(s) } }
    for s in ["com.apple.dt.Xcode.plist", "com.apple.dt.xcodebuild.plist", "InstrumentsShareExtension", "Developer/DVTDownloads"] { expect(inXcode(s)?.preselected == true, "plik Xcode'a: \(s)") }
    for s in ["installondemand", "Developer/Xcode"] { expect(inXcode(s).map { $0.confidence == .unsure && !$0.preselected } == true, "Xcode, do sprawdzenia: \(s)") }
    expect(!xcode.contains { $0.path.contains("com.apple.Notes") || $0.path.contains("finder") || $0.path.hasSuffix("Inne") }, "Xcode nie zabiera plików systemu")
    for k in [Kind.leftover, .cache, .log, .temp, .containerCache] { expect(blocked(l + "/Preferences/com.apple.dt.Xcode.plist", k) && blocked(env.cache + "/com.apple.WebKit.GPU+pl.test.edytor", k), "pliki Apple tylko przy odinstalowaniu: \(k)") }
    for p in [l + "/Containers/com.apple.Notes", l + "/Developer/Inne", l + "/Developer", env.system("/private/var/db/receipts"), env.system("/private/var/db")] { expect(blocked(p, .appFile), "nadal chronione: \(p)") }
    // Gra: pliki osobno, zapisy osobno
    let race = scanner.files(of: inventory.apps.first { $0.name == "PGR4" }!, in: inventory)
    func inRace(_ s: String) -> Item? { race.first { $0.path.hasSuffix(s) } }
    expect(inRace("pgr4/game")?.isSelectable == true && inRace("pgr4/logs")?.isSelectable == true && inRace("/pgr4") == nil, "pliki gry do zaznaczenia, bez całego folderu")
    expect(inRace("pgr4/user").map { $0.isSelectable && $0.warning != nil && !$0.preselected } == true, "zapisy z ostrzeżeniem, odznaczone")
    expect(inRace("910370A82955.plist")?.confidence == .unsure, "ślad po awarii")
    let signal = scanner.files(of: inventory.apps.first { $0.name == "Signal" }!, in: inventory)
    expect(signal.first { $0.path.hasSuffix("Application Support/Signal") }?.confidence == .locked, "dane Signala zablokowane")

    // Resztki
    let left = scanner.leftovers(in: inventory), leftItems = left.flatMap(\.items)
    expect(leftItems.allSatisfy { !$0.preselected }, "resztki nigdy niezaznaczone")
    expect(left.first { $0.id == "com.dawny.program" }?.items.count == 2, "resztki zgrupowane")
    let star = left.filter { $0.items.contains { $0.path.lowercased().replacingOccurrences(of: " ", with: "").contains("gwiezdnagra") } }
    expect(star.count == 1 && star[0].items.count == 3 && star[0].title == "Gwiezdna Gra", "rozrzucony program w jednej grupie: \(star.map(\.title))")
    let trip = left.first { $0.id == "com.studio.wielkaprzygoda" }
    expect(trip?.items.count == 2 && trip?.title == "Wielka Przygoda", "pomocnik dołączony, ładna nazwa: \(trip?.title ?? "-")")
    expect(left.first { $0.id == "com.studio.inna" }?.items.count == 1, "inny program tej samej firmy osobno")
    expect(left.first { $0.title == "Wspólne składniki programów" }?.items.count == 2, "wspólne składniki razem")
    expect(left.first { $0.id == "puste" }?.items.count == 2, "puste ślady w jednym wierszu")
    expect(Set(leftItems.map(\.path)).count == leftItems.count, "żaden plik w dwóch grupach")
    expect(leftItems.first { $0.path.hasSuffix("BlueStacks") }?.confidence == .unsure, "BlueStacks wykryty")
    expect(leftItems.contains { $0.path.hasSuffix("com.dawny.agent.plist") }, "agent bez programu")
    expect(!leftItems.contains { $0.path.contains("pl.test.edytor.") || $0.path.contains("com.apple") || $0.path.contains("Signal") || $0.path.contains("pgr4/user") }, "resztki bez cudzych i chronionych")

    expect(leftItems.first { $0.path.hasSuffix("Ukryta Firma") }?.reason.contains("Ukryty") == true, "resztka z ukrytym programem")

    // Duże foldery
    let deep = scanner.explore(in: inventory).flatMap(\.items)
    func big(_ s: String) -> Item? { deep.first { $0.path.hasSuffix(s) } }
    expect(deep.allSatisfy { !$0.preselected && $0.confidence != .sure }, "duże foldery nigdy niezaznaczone")
    expect(big("BlueStacks")?.confidence == .unsure && big("BlueStacks")?.reason.contains("Android") == true, "BlueStacks objaśniony")
    expect(big("/.staryemulator")?.confidence == .unsure, "ukryty folder znaleziony")
    expect(big("/.ssh")?.confidence == .locked, "klucze zablokowane")
    expect(big("film.mov") == nil, "pojedyncze pliki mają własną listę")
    expect(big("Ukryta Firma")?.reason.contains("Ukryty") == true, "folder z ukrytym programem")
    expect(remover.remove(deep.filter { $0.confidence == .locked }, mode: .permanent).allSatisfy { !$0.isDone }, "zablokowanych nie da się usunąć")

    // Usuwanie do Kosza i przywracanie
    let done = remover.remove(files.filter(\.preselected), mode: .trash)
    expect(done.allSatisfy(\.isDone), "odinstalowanie do Kosza: \(done.filter { !$0.isDone }.map { "\($0.item.path) \($0.status)" })")
    expect(!FS.exists(editor.path) && !FS.exists(l + "/Preferences/pl.test.edytor.plist"), "program zniknął")
    expect(FS.exists(l + "/Application Support/Testowy Edytor/projekty.db") && FS.exists(l + "/Preferences/pl.test.drugi.plist"), "niezaznaczone zostały")
    let waiting = remover.journal.savings(), freeable = done.reduce(Int64(0)) { $0 + $1.item.size.frees }
    expect(waiting.freed == 0 && waiting.count == 0 && waiting.inTrash == freeable, "rzeczy w Koszu nie liczą się jako odzyskane: \(waiting)")
    let entry = remover.journal.entries().first { $0.path == editor.path }
    expect(entry != nil && remover.journal.canRestore(entry!), "wpis w historii")
    expect(entry.flatMap { remover.journal.restore($0) } == nil && FS.exists(editor.path + "/Contents/Info.plist"), "przywrócenie z Kosza")
    let afterRestore = remover.journal.savings()
    expect(afterRestore.inTrash == freeable - (entry?.frees ?? 0) && afterRestore.freed == 0, "przywrócone nie liczy się wcale")
    // Opróżnienie sztucznego Kosza
    for n in FS.list(env.trash) where FS.isInside(env.trash, env.root) { try? FileManager.default.removeItem(atPath: env.trash + "/" + n) }
    let emptied = remover.journal.savings()
    expect(emptied.inTrash == 0 && emptied.freed == afterRestore.inTrash && emptied.count == done.count - 1, "po opróżnieniu Kosza miejsce odzyskane: \(emptied)")
    expect(remover.journal.savings() == emptied, "licznik stały przy ponownym liczeniu")

    // Trwałe usuwanie: dowiązanie w środku znika, cel zostaje
    let cache = caches.first { $0.path == l + "/Caches/com.sam.cache" }!
    expect(remover.remove([cache], mode: .permanent).first?.status == .deleted && !FS.exists(cache.path), "trwałe usunięcie")
    expect(remover.journal.savings().freed == emptied.freed + cache.size.frees, "trwałe usunięcie od razu odzyskuje miejsce")
    expect(FS.exists(mac.outside + "/skarb/klejnot"), "cel dowiązania nietknięty")
    let box = caches.first { $0.kind == .containerCache }!
    _ = remover.remove([box], mode: .permanent)
    expect(FS.exists(box.path) && FS.list(box.path).isEmpty && FS.exists(l + "/Containers/com.piaskownica/Data/Documents/wazne"), "kontener: tylko zawartość Caches")

    if let offline { _ = remover.remove([offline], mode: .permanent) }
    expect(!FS.exists(pages + "CacheStorage") && FS.exists(pages + "Database/x") && FS.exists(pages + "ScriptCache/x") && FS.exists(l + "/Application Support/Przegladarka/Default/Cookies"), "znikają tylko pliki stron")

    // Podmiana pliku po skanowaniu
    let dmg = junkItems.first { $0.path.hasSuffix("Instalator.dmg") }!
    try? FileManager.default.moveItem(atPath: dmg.path, toPath: dmg.path + ".stary")
    mac.file(dmg.path, 10)
    if case .skipped = remover.remove([dmg], mode: .permanent)[0].status {} else { expect(false, "podmieniony plik pominięty") }
    expect(FS.exists(dmg.path), "podmieniony plik został")
    // Podmiana folderu nadrzędnego na dowiązanie
    let temp = junkItems.first { $0.path.hasSuffix("com.stary.temp") }!
    try? FileManager.default.moveItem(atPath: env.temp, toPath: mac.outside + "/T")
    try? FileManager.default.createSymbolicLink(atPath: env.temp, withDestinationPath: mac.outside + "/T")
    if case .skipped = remover.remove([temp], mode: .permanent)[0].status {} else { expect(false, "dowiązanie w ścieżce") }
    expect(FS.exists(mac.outside + "/T/com.stary.temp/x"), "nic nie zniknęło przez dowiązanie")

    // Ikony według rodzaju
    for (names, genre) in [(["com.gameloft.asphalt9mac"], Genre.game), (["net.battle.bootstrapper"], .game), (["driveclub-recomp"], .game), (["BlueStacks"], .machine), (["org.mozilla.firefox"], .browser),
                           (["ch.protonmail.desktop"], .mail), (["4R6749AYRE.com.pixelmator"], .graphics), (["com.spotify.installer"], .music), (["group.com.netflix.NGP"], .game), (["com.netflix.Netflix"], .video),
                           (["com.agilebits.onepassword7-helper"], .security), (["CleanMyMac X"], .tool), (["io.github.omlahore.removemacai.app"], .tool), (["com.charliemonroe.Downie.Safari"], .video), (["UnleashedRecomp"], .game), (["Nieznany Folder"], .unknown), (["com.marcin.program"], .unknown), (["Archiwum", "Zenobia"], .unknown)] {
        expect(Genre.of(names) == genre, "rodzaj \(names): \(Genre.of(names))")
    }

    // Sortowanie programów
    func day(_ n: Double) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + n * 86_400) }
    var sample = Array(inventory.apps.sorted { $0.name < $1.name }.prefix(4))   // Drugi, Signal, Testowy Edytor, Ukryty
    expect(sample.count == 4, "cztery sztuczne programy")
    for (i, used) in [day(5), nil, nil, day(1)].enumerated() { sample[i].lastUsed = used; sample[i].added = day(Double(i)) }
    let known = [sample[0].path: AppFacts(size: 10, touched: day(9)), sample[1].path: AppFacts(size: 30, touched: day(3)), sample[2].path: AppFacts(size: 20, touched: nil)]
    func order(_ o: AppOrder) -> [Int] { o.sort(sample.reversed(), known).map { a in sample.firstIndex { $0.path == a.path }! } }
    expect(order(.name) == [0, 1, 2, 3], "po nazwie: \(order(.name))")
    expect(order(.size) == [1, 2, 0, 3], "od największego, niepoliczone na końcu: \(order(.size))")
    expect(order(.oldest) == [2, 3, 1, 0], "bez śladów pierwsze, data użycia ważniejsza od danych: \(order(.oldest))")
    expect(order(.newest) == [0, 1, 3, 2], "ostatnio używane: \(order(.newest))")
    expect(order(.added) == [3, 2, 1, 0], "ostatnio dodane: \(order(.added))")
    let some = inventory.apps.first { $0.name == "Drugi" }!, someFiles = scanner.files(of: some, in: inventory)
    let measured = scanner.facts(of: some, in: inventory)
    expect(measured.size == someFiles.reduce(0) { $0 + $1.size.total } && measured.size > someFiles[0].size.total && measured.touched != nil, "rozmiar razem z danymi")

    // Hasło administratora: folder bez prawa zapisu, a „administrator” to skrypt, który na chwilę je przywraca
    let second = inventory.apps.first { $0.name == "Drugi" }!, secondFiles = scanner.files(of: second, in: inventory), apps = env.system("/Applications")
    let prefs = l + "/Preferences/pl.test.drugi.plist"
    chmod(apps, 0o555)
    expect(scanner.files(of: second, in: inventory).first.map { $0.admin && $0.preselected } == true, "program z hasłem od razu zaznaczony")
    let refused = Remover(env: env, admin: Admin { _, _ in .cancelled }).remove(secondFiles, mode: .trash)
    expect(refused.first?.status == .needsAdmin && FS.exists(second.path) && FS.exists(prefs), "bez hasła nie ruszamy programu ani danych")
    expect(refused.dropFirst().allSatisfy { $0.status == .skipped(Remover.waits) }, "dane czekają na program")
    let asked = Counter()
    let root = Remover(env: env, admin: Admin { prompt, args in
        asked.add()
        chmod(apps, 0o755); defer { chmod(apps, 0o555) }
        return Admin.unprivileged.run(prompt, args)
    })
    let opened = Counter()
    let granted = root.remove(secondFiles, mode: .trash, asking: { _ in opened.add() })
    expect(granted.allSatisfy(\.isDone) && !FS.exists(second.path) && !FS.exists(prefs), "z hasłem znika program i dane: \(granted.map(\.status))")
    expect(asked.value == 1 && opened.value == 2, "jedno pytanie o hasło na całą operację")
    let back = root.journal.entries().first { $0.path == second.path }!
    expect(root.restore([back]).isEmpty && FS.exists(second.path + "/Contents/Info.plist") && asked.value == 2, "przywrócenie z hasłem")
    expect(root.journal.entries().first { $0.id == back.id }?.restored == true, "przywrócenie zapisane w historii")
    chmod(apps, 0o755)

    // macOS odmawia mimo hasła: program ma zostać cały, a nie opróżniony do połowy
    chmod(apps, 0o555)
    let denied = Remover(env: env, admin: .unprivileged).remove(scanner.files(of: second, in: inventory), mode: .permanent)
    chmod(apps, 0o755)
    if case .failed = denied.first?.status {} else { expect(false, "odmowa zgłoszona: \(denied.map(\.status))") }
    expect(FS.exists(second.path + "/Contents/Info.plist"), "odmowa nie psuje programu")
    expect(denied.dropFirst().allSatisfy { !$0.isDone }, "dane zostają, gdy program został")

    // Gra odinstalowana bez zapisów: pliki gry znikają, zapisy zostają i nie trafiają do resztek
    let raceApp = inventory.apps.first { $0.name == "PGR4" }!
    // Te same dane w programie i w folderze gry, zapisane na dysku raz
    let inside = raceApp.path + "/Contents/Resources/gra.bin", beside = l + "/Application Support/pgr4/game/gra.bin"
    mac.file(inside, 3_000_000); sync(); clonefile(inside, beside, 0)
    func part(_ end: String) -> Item { scanner.files(of: raceApp, in: inventory).first { $0.path.hasSuffix(end) }! }
    expect(part("pgr4/game").size.shares(with: part("PGR4.app").size), "gra i folder dzielą dane")
    let sum0 = remover.journal.savings()
    _ = remover.remove([part("pgr4/game")], mode: .permanent)
    let sum1 = remover.journal.savings()
    expect(sum1.freed - sum0.freed < 1_000_000 && (sum1.copies ?? 0) - (sum0.copies ?? 0) >= 2_900_000, "sama kopia nie zwalnia miejsca i jest policzona osobno")
    expect(part("PGR4.app").size.frees >= 3_000_000, "ostatnia kopia zwalnia całość")
    try? FileManager.default.createDirectory(atPath: FS.parent(beside), withIntermediateDirectories: true)
    clonefile(inside, beside, 0)
    _ = remover.remove([part("pgr4/game")], mode: .trash)
    let sum2 = remover.journal.savings()
    _ = remover.remove([part("PGR4.app")], mode: .trash)
    let sum3 = remover.journal.savings()
    expect(sum2.inTrash - sum1.inTrash < 1_000_000 && sum3.inTrash - sum1.inTrash >= 3_000_000 && sum3.inTrash - sum1.inTrash < 3_600_000, "obie kopie w Koszu, wrzucone osobno: \(sum3.inTrash - sum1.inTrash)")
    for e in remover.journal.entries().prefix(2) { expect(remover.journal.restore(e) == nil, "przywrócone: \(e.path)") }
    let saves = l + "/Application Support/pgr4/user/zapis.sav"
    let chosen = scanner.files(of: raceApp, in: inventory).filter { $0.isSelectable && $0.warning == nil }
    expect(remover.remove(chosen, mode: .permanent).allSatisfy(\.isDone) && FS.exists(saves) && !FS.exists(l + "/Application Support/pgr4/game"), "gra usunięta, zapisy zostały")
    mac.file(l + "/Application Support/pgr4/game/dane.bin", 300_000)
    let after = scanner.leftovers(in: Inventory.load(env)).flatMap(\.items)
    expect(after.contains { $0.path.hasSuffix("pgr4/game") && $0.isSelectable } && !after.contains { $0.path.hasSuffix("pgr4/user") || $0.path.hasSuffix("/pgr4") }, "resztki gry bez zapisów")

    // Ten sam skrypt przy próbach oszukania go
    let pit = base + "/skrypt", script = Admin.unprivileged
    func id(_ p: String) -> String { let i = FS.info(p)!; return "\(i.device):\(i.inode)" }
    for n in ["zwykły", "; touch oszukany $(touch oszukany2) 'x' \"y\"", "-rf", "podmieniony", "zostaje"] { mac.file(pit + "/a/" + n + "/x", 10) }
    mac.file(pit + "/cel/x", 10)
    let pitReal = FS.real(pit)!
    try? FileManager.default.createSymbolicLink(atPath: pit + "/link", withDestinationPath: pit + "/a")
    for n in ["zwykły", "; touch oszukany $(touch oszukany2) 'x' \"y\"", "-rf"] {
        _ = script.perform([.init(path: pitReal + "/a/" + n, id: id(pit + "/a/" + n), target: nil)], prompt: "", mustFirst: false)
        expect(!FS.exists(pit + "/a/" + n), "skrypt usuwa dziwną nazwę: \(n)")
    }
    expect(FS.list(pit + "/a") == ["podmieniony", "zostaje"] && !FS.exists(pit + "/oszukany"), "nazwa pliku nie staje się poleceniem")
    _ = script.perform([.init(path: pitReal + "/a/podmieniony", id: "1:1", target: nil)], prompt: "", mustFirst: false)
    expect(FS.exists(pit + "/a/podmieniony/x"), "skrypt nie rusza pliku o innym numerze")
    _ = script.perform([.init(path: pitReal + "/link/zostaje", id: id(pit + "/a/zostaje"), target: nil)], prompt: "", mustFirst: false)
    expect(FS.exists(pit + "/a/zostaje/x"), "skrypt nie idzie przez dowiązanie")
    _ = script.perform([.init(path: pitReal + "/a/zostaje", id: id(pit + "/a/zostaje"), target: pitReal + "/cel")], prompt: "", mustFirst: false)
    expect(FS.exists(pit + "/a/zostaje/x") && FS.list(pit + "/cel") == ["x"], "skrypt niczego nie nadpisuje")
    _ = script.perform([.init(path: pitReal + "/a/podmieniony", id: "1:1", target: nil), .init(path: pitReal + "/a/zostaje", id: id(pit + "/a/zostaje"), target: nil)], prompt: "", mustFirst: true)
    expect(FS.exists(pit + "/a/zostaje/x"), "gdy program zostaje, skrypt nie rusza reszty")
    expect(remover.remove(signal, mode: .trash).filter { $0.item.path.hasSuffix("Application Support/Signal") }.allSatisfy { !$0.isDone } && FS.exists(l + "/Application Support/Signal/sql/db.sqlite"), "dane Signala zostają")

    // Data ostatniej zmiany pomija .DS_Store
    let old = base + "/stary"
    mac.file(old + "/plik", 10)
    try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: old + "/plik")
    mac.file(old + "/.DS_Store", 10)
    expect(Size.measure(old).newest == Date(timeIntervalSince1970: 1_000_000_000), "data bez .DS_Store")

    // Klony APFS i twarde dowiązania
    let clones = base + "/klony"
    try? FileManager.default.createDirectory(atPath: clones, withIntermediateDirectories: true)
    mac.file(clones + "/a", 4_000_000)
    sync()
    clonefile(clones + "/a", clones + "/b", 0)
    link(clones + "/a", clones + "/c")
    let b = Size.measure(clones + "/b")
    expect(b.total >= 4_000_000 && b.frees < 100_000 && b.isShared, "klon: razem \(b.total), zwolni \(b.frees)")
    expect(Size.measure(clones + "/c").frees == 0, "twarde dowiązanie nic nie zwolni")

    let a = Size.measure(clones + "/a"), alone = Size.measure(clones + "/b")
    expect(Size.frees(of: [alone]) < 100_000, "sam klon nic nie zwolni")
    clonefile(clones + "/b", clones + "/d", 0)
    let trio = clones + "/para"
    try? FileManager.default.createDirectory(atPath: trio, withIntermediateDirectories: true)
    mac.file(trio + "/x", 3_000_000); sync(); clonefile(trio + "/x", trio + "/y", 0)
    let x = Size.measure(trio + "/x"), y = Size.measure(trio + "/y")
    expect(x.frees < 100_000 && Size.frees(of: [x, y]) >= 3_000_000 && Size.frees(of: [x, y]) < 3_200_000, "obie kopie naraz zwalniają miejsce: \(Size.frees(of: [x, y]))")
    expect(Size.measure(trio).frees >= 3_000_000, "folder z obiema kopiami")
    expect(a.total >= 4_000_000, "oryginał policzony")
    // Plik skompresowany przez macOS
    mac.plist(clones + "/tekst", ["a": String(repeating: "nubo ", count: 900_000)])
    for arguments in [["-c", clones + "/tekst", clones + "/archiwum"], ["-x", "--hfsCompression", clones + "/archiwum", clones + "/skompresowany"]] {
        let ditto = Process(); ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto"); ditto.arguments = arguments
        try? ditto.run(); ditto.waitUntilExit()
    }
    let packed = Size.measure(clones + "/skompresowany")
    expect(packed.total > 0 && packed.total < 2_000_000 && packed.frees == packed.total, "skompresowany plik zwalnia całe miejsce: \(packed.total) \(packed.frees)")

    updateTests(mac, expect)
    installTests(mac, expect)
    ownTests(mac, expect)
    brewTests(mac, expect)
    bigFileTests(mac, expect)
    ownerTests(mac, expect)
    historyTests(mac, expect)

    print("\(count - failures) z \(count) testów OK")
    return failures == 0 ? 0 : 1
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0
    var value: Int { lock.withLock { n } }
    func add() { lock.withLock { n += 1 } }
}
