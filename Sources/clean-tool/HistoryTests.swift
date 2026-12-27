import Foundation
import CleanCore

/// Dane zainstalowanych programów w dużych folderach.
func ownerTests(_ mac: FakeMac, _ expect: (Bool, String) -> Void) {
    let env = mac.env, l = env.library, inventory = Inventory.load(env), remover = Remover(env: env), app = env.system("/Applications/Wielkolud.app")
    let folder = l + "/Application Support/Wielkolud"
    func scan(_ r: Running) -> [Batch] { DiskScanner(env: env, running: r, fullAccess: true).explore(in: inventory) }
    let groups = scan(.none), items = groups.flatMap(\.items)
    let data = items.first { $0.path == folder }
    expect(data?.isSelectable == true && data?.owner == app && data?.preselected == false, "dane zainstalowanego programu można zaznaczyć: \(data?.reason ?? "-")")
    expect(groups.allSatisfy { g in g.items.allSatisfy { $0.isSelectable == (g.id != "protected") } }, "kłódki tylko w grupie Chronione")
    expect(groups.last?.id == "protected", "Chronione na końcu")
    let game = items.first { $0.path.hasSuffix("/pgr4") }
    expect(game?.confidence == .locked && game?.reason.contains("zapisy gry") == true, "folder z zapisami dalej chroniony: \(game?.reason ?? "-")")
    expect(items.first { $0.path.hasSuffix("/Application Support/Signal") }.map { $0.confidence == .locked && $0.owner == nil } == true, "Signal dalej chroniony")
    expect(items.first { $0.path.hasSuffix("BlueStacks") }?.owner == nil, "resztka nie ma właściciela")
    let busy = scan(Running(ids: [], names: ["Wielkolud"])).flatMap(\.items).first { $0.path == folder }
    expect(busy?.owner == app && busy?.reason.contains("Program działa") == true, "działający program oznaczony")
    guard let data else { return }
    expect(remover.remove([data], mode: .trash).allSatisfy(\.isDone) && !FS.exists(folder) && FS.exists(app), "dane w Koszu, program został")
    let entry = remover.journal.entries().first { $0.path == folder }
    expect(entry.flatMap { remover.journal.restore($0) } == nil && FS.exists(folder + "/poziomy.pak"), "dane wróciły z Kosza")
}

func historyTests(_ mac: FakeMac, _ expect: (Bool, String) -> Void) {
    let env = mac.env, l = env.library, remover = Remover(env: env), journal = remover.journal
    func items(_ names: String...) -> [Item] {
        for n in names { mac.file(l + "/Caches/" + n + "/x", 30_000) }
        return DiskScanner(env: env, running: .none, fullAccess: true).caches().flatMap(\.items).filter { names.contains(FS.name($0.path)) }
    }
    _ = remover.remove(items("com.trwale.jeden"), mode: .permanent)
    _ = remover.remove(items("com.kosz.dwa", "com.kosz.trzy"), mode: .trash)
    let before = journal.savings()
    let two = journal.entries().first { $0.path.hasSuffix("com.kosz.dwa") }!, three = journal.entries().first { $0.path.hasSuffix("com.kosz.trzy") }!
    expect(before.inTrash > 0, "coś czeka w Koszu")

    journal.clear(keepingTrash: true)
    expect(!journal.visible().isEmpty && journal.visible().allSatisfy(journal.canRestore), "zostało tylko to, co da się przywrócić: \(journal.visible().count)")
    expect(journal.savings() == before, "suma bez zmian po czyszczeniu: \(journal.savings()) \(before)")
    expect(journal.restore(two) == nil && FS.exists(two.path), "nadal da się przywrócić")

    let middle = journal.savings()
    journal.clear(keepingTrash: false)
    expect(journal.visible().isEmpty, "historia pusta")
    expect(FS.exists(three.trash!), "plik w Koszu nietknięty")
    expect(journal.savings() == middle, "suma bez zmian po czyszczeniu wszystkiego")
    // Opróżnienie sztucznego Kosza: miejsce się dolicza, a ukryte wpisy znikają z pliku.
    for n in FS.list(env.trash) where FS.isInside(env.trash, env.root) { try? FileManager.default.removeItem(atPath: env.trash + "/" + n) }
    let after = journal.savings()
    expect(after.inTrash == 0 && after.freed == middle.freed + middle.inTrash && journal.entries().isEmpty, "po opróżnieniu Kosza doliczone, nic nie zostało: \(after) \(middle)")
    expect(journal.savings() == after, "drugie liczenie daje to samo")
    journal.clear(keepingTrash: false)
    expect(journal.savings() == after, "czyszczenie pustej historii niczego nie zmienia")
}
