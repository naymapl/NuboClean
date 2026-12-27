import Foundation
import CleanCore

extension FakeMac {
    private func big(_ path: String, _ bytes: Int = 1_700_000) {
        try! FileManager.default.createDirectory(atPath: FS.parent(path), withIntermediateDirectories: true)
        try! Data(repeating: 7, count: bytes).write(to: URL(fileURLWithPath: path))
    }

    func addBigFiles() {
        let h = env.home, l = env.library
        big(h + "/Downloads/gra.rar", 4_000_000)
        big(h + "/Downloads/iphone/wakacje.mov", 3_000_000)
        big(h + "/Projekty/dane/zrzut.bin", 2_000_000)
        big(h + "/Downloads/maly.zip", 900_000)
        big(h + "/Documents/kopia.zip", 2_500_000)
        big(h + "/Pictures/film.mp4")
        big(h + "/.ukryte/gra/pak0.pak")
        big(h + "/.Trash/stary.zip")
        // Paczka: jeden element, a nie pliki ze środka
        big(h + "/Maszyny/Windows.rtfd/dysk.img", 5_000_000)
        // Program poza folderem Aplikacje
        big(h + "/Narzedzia/Program.app/Contents/MacOS/x", 2_000_000)
        // Dane programu, komunikatora i iCloud
        app("/Applications/Wielkolud.app", id: "pl.duze.wielkolud")
        big(l + "/Application Support/Wielkolud/poziomy.pak", 3_500_000)
        big(l + "/Application Support/Signal/sql/db.sqlite", 2_000_000)
        big(l + "/Mobile Documents/com~apple~CloudDocs/projekt.psd", 2_200_000)
        // Tak samo jak plik zostawiony tylko w iCloud: duży z nazwy, na dysku nic
        FileManager.default.createFile(atPath: h + "/Downloads/tylko-w-chmurze.psd", contents: nil)
        truncate(h + "/Downloads/tylko-w-chmurze.psd", 900_000_000)
        link(h + "/Downloads/gra.rar", h + "/Projekty/gra-druga-nazwa.rar")
        symlink(h + "/Documents", h + "/Projekty/skrot")
    }
}

func bigFileTests(_ mac: FakeMac, _ expect: (Bool, String) -> Void) {
    mac.addBigFiles()
    let env = mac.env, h = env.home, l = env.library, inventory = Inventory.load(env), remover = Remover(env: env), guardian = Guardian(env: env)
    let groups = DiskScanner(env: env, running: .none, fullAccess: true).bigFiles(in: inventory), items = groups.flatMap(\.items)
    func one(_ s: String) -> Item? { items.first { $0.path.hasSuffix(s) } }
    let own = groups.first { $0.id == "files-own" }?.items ?? []
    expect(Set(own.map { FS.name($0.path) }) == ["gra.rar", "wakacje.mov", "zrzut.bin", "film.mov", "x"], "własne duże pliki: \(own.map(\.path))")
    expect(own.first?.path.hasSuffix("/Downloads/gra.rar") == true && own.first?.reason == "~/Downloads", "największy pierwszy, z folderem: \(own.first?.reason ?? "-")")
    expect(own.allSatisfy { $0.isSelectable && $0.confidence == .sure }, "własne pliki można zaznaczyć")
    expect(items.allSatisfy { !$0.preselected }, "duże pliki nigdy niezaznaczone")
    for s in ["/Documents/kopia.zip", "/Pictures/film.mp4", "/Maszyny/Windows.rtfd"] { expect(one(s)?.confidence == .locked && groups.first { $0.id == "files-documents" }?.items.contains { $0.path.hasSuffix(s) } == true, "chronione: \(s)") }
    for s in ["poziomy.pak", "db.sqlite", "projekt.psd", "/.ukryte/gra/pak0.pak"] { expect(one(s)?.confidence == .locked, "tylko do obejrzenia: \(s)") }
    expect(one("poziomy.pak")?.reason == "Należy do: Wielkolud", "właściciel pliku: \(one("poziomy.pak")?.reason ?? "-")")
    expect(one("projekt.psd")?.reason.contains("iCloud") == true, "plik z iCloud objaśniony")
    for s in ["maly.zip", "tylko-w-chmurze.psd", "stary.zip", "dysk.img", "MacOS/x", "gra-druga-nazwa.rar"] { expect(one(s) == nil, "pominięty: \(s)") }
    expect(!items.contains { $0.path.contains("/node_modules/") }, "pliki po budowaniu pominięte")
    expect(!items.contains { $0.path.contains("/skrot/") }, "dowiązania nieśledzone")

    // Ostatnie słowo ma ochrona, nawet gdyby lista się pomyliła
    for p in [h + "/Documents/kopia.zip", h + "/Pictures/film.mp4", h + "/Projekty/skrot/kopia.zip", h + "/.ukryte/gra/pak0.pak", h + "/Maszyny/Windows.rtfd", h + "/Maszyny/Windows.rtfd/dysk.img", h + "/Narzedzia/Program.app/Contents/MacOS/x",
              l + "/Application Support/Wielkolud/poziomy.pak", l + "/Application Support/Signal/sql/db.sqlite", l + "/Mobile Documents/com~apple~CloudDocs/projekt.psd", h + "/Downloads", h + "/Projekty/dane", env.system("/Applications/Wielkolud.app")] {
        expect(guardian.check(p, .bigFile) != .allowed, "nie do usunięcia: \(p.dropFirst(env.root.count))")
    }
    expect(guardian.check(h + "/Projekty/dane/zrzut.bin", .bigFile) == .allowed, "zwykły plik wolno usunąć")

    // Bez pełnego dostępu nie zagląda tam, gdzie macOS by o to pytał
    let shy = DiskScanner(env: env, running: .none, fullAccess: false).bigFiles(in: inventory).flatMap(\.items)
    expect(!shy.contains { $0.path.contains("/Documents/") || $0.path.contains("/Pictures/") || $0.path.contains("Mobile Documents") } && shy.contains { $0.path.hasSuffix("gra.rar") }, "bez pełnego dostępu omija dokumenty")

    // Usuwanie i przywracanie
    guard let movie = one("wakacje.mov"), let dump = one("zrzut.bin") else { return }
    expect(remover.remove([movie], mode: .trash).allSatisfy(\.isDone) && !FS.exists(movie.path), "duży plik do Kosza")
    let entry = remover.journal.entries().first { $0.path == movie.path }
    expect(entry.flatMap { remover.journal.restore($0) } == nil && FS.exists(movie.path), "przywrócony z Kosza")
    // Podmieniony od czasu skanowania
    try? FileManager.default.removeItem(atPath: dump.path)
    FileManager.default.createFile(atPath: dump.path, contents: Data("nowy".utf8))
    expect(remover.remove([dump], mode: .permanent).allSatisfy { !$0.isDone } && FS.exists(dump.path), "podmienionego pliku nie rusza")
    expect(remover.remove(items.filter { $0.confidence == .locked }, mode: .permanent).allSatisfy { !$0.isDone }, "chronionych plików nie da się usunąć")
}
