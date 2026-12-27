import Foundation
import CleanCore

// clean-tool test                  testy na sztucznych plikach w nowym folderze tymczasowym
// clean-tool scan caches|junk|explore|files|leftovers|apps|"Nazwa programu"    skan prawdziwego dysku, tylko do odczytu
// clean-tool fake <nowy folder>    sztuczny „Mac” do ręcznej próby w aplikacji
let args = Array(CommandLine.arguments.dropFirst())

func mb(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
func show(_ groups: [Batch]) {
    for g in groups {
        print("\n## \(g.genre == .unknown ? "" : "[\(g.genre.rawValue)] ")\(g.title)  \(mb(g.total))  (\(g.items.count))\(g.note.isEmpty ? "" : "  – \(g.note)")")
        for i in g.items.prefix(40) {
            print("  \(i.preselected ? "x" : "-") \(i.confidence.rawValue) \(mb(i.size.total))\(i.size.isShared ? " [zwolni \(mb(i.size.frees))]" : "")\(i.admin ? " ADMIN" : "")  \(i.path)  | \(i.reason)")
        }
    }
}

switch args.first {
case "test": exit(runTests())
case "fake" where args.count == 2:
    guard !FS.exists(args[1]) else { print("Folder już istnieje"); exit(1) }
    let m = try FakeMac(at: args[1])
    m.addUpdates()
    m.addInstalls()
    m.addBrew()
    m.addBigFiles()
    print(m.env.root)
case "updates":
    let u = Updates(env: .live), apps = Inventory.load(.live).apps, t = Date()
    let found = try await u.check(apps)
    print("czas \(Date().timeIntervalSince(t)) s")
    for a in u.compare(apps, found) {
        let r = a.release
        switch a.state {
        case .available: print(a.proof == .none ? "RECZNIE " : a.proof == .checksum ? "suma+   " : Installer.canVerify(a.path) ? "podpis+ " : "PODPIS? ", terminator: ""); print("NOWA    \(a.name): \(a.version) -> \(r!.version) [\(r!.source.rawValue)\(r!.byName ? ", po nazwie" : "")] \(r!.date?.description.prefix(10) ?? "-") \(r!.size.map(mb) ?? "-") \(r!.download?.absoluteString.prefix(70) ?? "-")")
            if args.contains("--notes") { let n = await u.notes(r!); print("        opis: \(n.count) wierszy"); n.prefix(5).forEach { print("          \($0.style): \($0.text.prefix(110))") } }
        case .current: print("ok      \(a.name): \(a.version) = \(r!.version) [\(r!.source.rawValue)\(r!.byName ? ", po nazwie" : "")]")
        case .unknown(let why): print("?       \(a.name): \(a.version) \(why)")
        }
    }
case "brew":
    // Tylko odczyt: bez „brew update”.
    guard let b = Homebrew(env: .live) else { print("Brak Homebrew"); exit(0) }
    let s = try await b.check(refresh: false)
    print("pakiety: \(s.count)")
    for p in s.packages { print("\(p.id) \(p.installed) -> \(p.latest)\(p.isPinned ? " PRZYPIĘTY" : "") na życzenie: \(p.isRequested) dla: \(p.neededBy) programy: \(p.apps) \(p.about ?? "-") \(p.page?.absoluteString ?? "-")") }
case "scan" where args.count >= 2:
    let start = Date()
    let s = DiskScanner(env: .live, running: .none, fullAccess: args.contains("--full"))
    switch args[1] {
    case "caches": show(s.caches())
    case "junk": show(s.junk())
    case "explore": show(s.explore(in: Inventory.load(.live)))
    case "files": show(s.bigFiles(in: Inventory.load(.live)))
    case "leftovers": show(s.leftovers(in: Inventory.load(.live)))
    case "apps": for a in Inventory.load(.live).apps { print(a.isHidden ? "UKRYTY" : "      ", a.name, a.version, a.bundleID ?? "-", a.path) }
    default:
        let inv = Inventory.load(.live)
        for a in inv.apps where a.name == args[1] { show([Batch(id: a.path, title: a.name, items: s.files(of: a, in: inv))]) }
    }
    print("\nCzas: \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
case "trash-check":
    // Prawdziwy Kosz, ale wyłącznie na pliku, który sami tu tworzymy.
    let env = Env.live, dir = env.library + "/Caches/pl.nayma.nuboclean-proba-" + UUID().uuidString
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: false)
    try Data("proba".utf8).write(to: URL(fileURLWithPath: dir + "/plik"))
    let mine = DiskScanner(env: env, running: .none, fullAccess: false).caches().flatMap(\.items).filter { $0.path == dir }
    let remover = Remover(env: env)
    let outcomes = remover.remove(mine, mode: .trash)
    print(mine.count, outcomes.map(\.status), "zniknął:", !FS.exists(dir))
    if let e = remover.journal.entries().first(where: { $0.path == dir }) { print("przywrócenie:", remover.journal.restore(e) ?? "OK", FS.exists(dir + "/plik")) }
    if FS.exists(dir) { try FileManager.default.removeItem(atPath: dir) }
default: print("clean-tool test | scan <co> | fake <folder>")
}
