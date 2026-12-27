import SwiftUI
import CleanCore

/// Zbędne pliki, pamięć podręczna, duże foldery i resztki: karty z grupami.
struct GroupsView: View {
    @ObservedObject var model: AppModel
    let section: Screen
    private let limit = 10
    /// W dużych: foldery albo pojedyncze pliki.
    @AppStorage("duze-pliki") private var files = false

    var body: some View {
        let groups = visible, isReady = model.groups[section] != nil
        Page(model: model, screen: section, status: isReady ? L("Znaleziono \(bytes(groups.reduce(0) { $0 + $1.total }))") + (section == .leftovers ? " · " + L("mogą tu być zapisy gier") : "") : L("Skanuję…"), isBusy: isReady && model.isBusy) {
            if section == .explore {
                Switcher(first: L("Foldery"), second: L("Pliki"), isSecond: $files)
            }
        } content: {
            if !isReady { Working(text: section == .explore ? L("Szukam dużych folderów i plików…") : L("Skanowanie…")) }
            else if groups.isEmpty, !model.search.isEmpty { ContentUnavailableView.search(text: model.search) }
            else if groups.isEmpty, section == .explore {
                ContentUnavailableView(files ? L("Nie ma dużych plików") : L("Nie ma dużych folderów"), systemImage: "checkmark.circle", description: Text(files ? L("Żaden plik nie zajmuje 100 MB.") : L("Żaden folder nie zajmuje 50 MB.")))
            }
            else if groups.isEmpty { ContentUnavailableView(L("Nic tu nie ma"), systemImage: "checkmark.circle", description: Text(L("Nie znaleziono plików do usunięcia."))) }
            else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(cards(groups)) { c in
                            ForEach(Array(c.lines.enumerated()), id: \.element.id) { i, line in
                                row(line).slice(first: i == 0, last: i == c.lines.count - 1)
                            }
                            Color.clear.frame(height: 14)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { SelectionBar(model: model, screen: section) }
        .alert(item: $model.toClose) { q in
            Alert(title: Text("Najpierw zamknij: \(q.names.joined(separator: ", "))"),
                  message: Text(L("Te dane są teraz w użyciu. Zapisz swoją pracę, a ja zamknę programy i pokażę, co zostanie usunięte.")),
                  primaryButton: .default(Text(L("Zamknij"))) { model.closeAndReview(q) }, secondaryButton: .cancel(Text(L("Anuluj"))))
        }
    }

    private var visible: [Batch] {
        var all = model.groups[section] ?? []
        if section == .explore { all = all.filter { $0.id.hasPrefix("files-") == files } }
        guard !model.search.isEmpty else { return all }
        func fits(_ s: String) -> Bool { s.localizedCaseInsensitiveContains(model.search) }
        // W resztkach grupa to jeden program, więc zostaje w całości.
        if section == .leftovers { return all.filter { g in fits(g.title) || g.items.contains { fits(FS.name($0.path)) } } }
        return all.compactMap { g in
            let items = g.items.filter { fits($0.title) || fits(FS.name($0.path)) || fits($0.reason) }
            return items.isEmpty ? nil : Batch(id: g.id, title: g.title, note: g.note, genre: g.genre, items: items)
        }
    }

    // MARK: Karty

    private struct Line: Identifiable {
        enum Kind { case group(Batch, open: Bool), item(Item, lock: Bool), more(Batch), small([Batch], open: Bool) }
        let id: String, kind: Kind
    }
    private struct Pack: Identifiable { let id: String; let lines: [Line] }

    /// Poniżej tej granicy to tylko ustawienia i drobne pliki.
    private let tiny: Int64 = 1_000_000

    private func cards(_ groups: [Batch]) -> [Pack] {
        guard section == .leftovers else { return groups.map { Pack(id: $0.id, lines: lines($0)) } }
        // Resztek bywa kilkadziesiąt, więc wszystkie są na dwóch kartach: większe i drobne.
        let big = groups.filter { $0.total >= tiny }, small = groups.filter { $0.total < tiny }
        let open = isOpen("drobne", true)
        return [Pack(id: "duże", lines: big.flatMap(lines)),
                Pack(id: "drobne", lines: small.isEmpty ? [] : [Line(id: "drobne", kind: .small(small, open: open))] + (open ? small.flatMap(lines) : []))].filter { !$0.lines.isEmpty }
    }

    private func key(_ id: String) -> String { "\(section)/\(id)" }
    private func isOpen(_ id: String, _ usual: Bool) -> Bool { model.expanded[key(id)] ?? usual }

    private func lines(_ g: Batch) -> [Line] {
        let isLocked = g.items.allSatisfy { !$0.isSelectable }
        // Grupa tylko do obejrzenia jest zwinięta, żeby nie zasłaniała tego, co można usunąć.
        // Podczas szukania wyniki nie mogą chować się w zwiniętej grupie.
        let open = section != .leftovers && !model.search.isEmpty || isOpen(g.id, section != .leftovers && !isLocked), all = model.showAll.contains(key(g.id))
        var list = [Line(id: g.id, kind: .group(g, open: open))]
        guard open else { return list }
        list += (all ? g.items : Array(g.items.prefix(limit))).map { Line(id: g.id + $0.path, kind: .item($0, lock: !isLocked)) }
        if !all, g.items.count > limit { list.append(Line(id: g.id + "/więcej", kind: .more(g))) }
        return list
    }

    @ViewBuilder private func row(_ line: Line) -> some View {
        switch line.kind {
        case .group(let g, let open): GroupRow(model: model, group: g, section: section, open: open) { model.expanded[key(g.id)] = !open }
        case .item(let i, let lock): ItemRow(model: model, item: i, showsLock: lock).padding(.leading, 24)
        case .more(let g):
            Button(L("Pokaż pozostałe (\(g.items.count - limit))")) { model.showAll.insert(key(g.id)) }.buttonStyle(.link).hand().padding(.leading, Card.text - 14).padding(.vertical, 9)
        case .small(let list, let open):
            GroupHeader(title: L("Drobne ślady"), caption: L("Poniżej 1 MB każdy."), symbol: "circle.grid.3x3", size: bytes(list.reduce(0) { $0 + $1.total }), open: open) { model.expanded[key("drobne")] = !open }
                check: { GroupCheck(model: model, items: list.flatMap(\.items), label: L("Zaznacz wszystkie drobne ślady")) } extra: {} trailing: {}
        }
    }
}

/// Pole wyboru całej grupy: puste, kreska albo zaznaczone.
struct GroupCheck: View {
    @ObservedObject var model: AppModel
    let items: [Item]
    let label: String
    var body: some View {
        let free = items.filter(\.isSelectable)
        Toggle(sources: free.map { i in Binding(get: { model.selected.contains(i.path) }, set: { model.set(i, $0) }) }, isOn: \.self) { Text(label) }
            .toggleStyle(.checkbox).labelsHidden().hand().disabled(free.isEmpty)
    }
}

private extension Genre {
    var symbol: String { look.0 }
    var title: String { look.1 }
    /// Nic kwadratowego: ikona stoi obok pola wyboru.
    private var look: (String, String) {
        switch self {
        case .game: ("gamecontroller", L("Gra"))
        case .browser: ("globe", L("Przeglądarka"))
        case .mail: ("envelope", L("Poczta"))
        case .chat: ("bubble.left.and.bubble.right", L("Rozmowy"))
        case .ai: ("sparkles", L("Sztuczna inteligencja"))
        case .graphics: ("paintbrush.pointed", L("Grafika i zdjęcia"))
        case .video: ("play.circle", L("Wideo"))
        case .music: ("music.note", L("Muzyka i dźwięk"))
        case .reading: ("book", L("Czytanie"))
        case .office: ("doc.text", L("Dokumenty i notatki"))
        case .cloud: ("cloud", L("Chmura i pobieranie"))
        case .security: ("lock.shield", L("Bezpieczeństwo"))
        case .machine: ("desktopcomputer", L("Emulator lub maszyna wirtualna"))
        case .developer: ("hammer", L("Programowanie"))
        case .tool: ("wrench.and.screwdriver", L("Narzędzie"))
        case .parts: ("shippingbox", L("Wspólne składniki"))
        case .empty: ("wind", L("Puste"))
        case .unknown: ("puzzlepiece.extension", L("Nie wiadomo, jaki to był program"))
        }
    }
}

struct GroupRow: View {
    @ObservedObject var model: AppModel
    let group: Batch
    let section: Screen
    let open: Bool
    let flip: () -> Void

    var body: some View {
        GroupHeader(title: group.title, caption: caption, symbol: section == .leftovers ? group.genre.symbol : group.symbol, size: bytes(group.total), open: open, flip: flip) {
            // Dużych folderów nie zaznacza się hurtem: każdy trzeba obejrzeć osobno.
            if section != .explore { GroupCheck(model: model, items: model.bulk(group, section), label: group.title) }
        } extra: {
            if section == .leftovers {
                if group.items.contains(where: { $0.confidence == .unsure }) { Tag(text: L("Do sprawdzenia"), color: .orange) }
                if group.items.contains(where: \.admin) { Tag(text: L("Hasło administratora"), color: .secondary) }
            }
        } trailing: {}
        .help(section == .leftovers ? group.genre.title : "")
    }

    private var caption: String {
        guard section == .leftovers else { return group.note }
        return [group.note, group.items.count > 1 ? elements(group.items.count) : nil,
                group.newest.map { L("ostatnia zmiana \($0.formatted(.relative(presentation: .named)))") }].compactMap { $0 }.joined(separator: " · ")
    }
}

private extension Batch {
    /// Ikona grupy, obrysowa jak w Resztkach.
    var symbol: String {
        switch id {
        case "installers": "arrow.down.circle"
        case "builds", "tools": "hammer"
        case "temp", "volatile": "clock"
        case "logs", "files-documents": "doc.text"
        case "relocated": "arrow.up.circle"
        case "ports", "elsewhere": "shippingbox"
        case "inner": "globe"
        case "containers": "cube"
        case "system": "desktopcomputer"
        case "hidden": "eye.slash"
        case "protected", "files-data": "lock"
        case "files-own": "person.crop.circle"
        case "data", "programs": "circle.hexagongrid"
        default: "folder"
        }
    }
}

private extension AppOrder {
    var title: String {
        switch self {
        case .name: L("Nazwa")
        case .size: L("Największe")
        case .oldest: L("Najdawniej używane")
        case .newest: L("Ostatnio używane")
        case .added: L("Ostatnio dodane")
        }
    }
}

struct AppsView: View {
    @ObservedObject var model: AppModel
    @AppStorage("kolejnosc-programow") private var order = AppOrder.name

    var body: some View {
        Page(model: model, screen: .apps, status: model.apps.isEmpty ? nil : plural(model.apps.count, "program", "programy", "programów"), isBusy: model.isSizing || model.isBusy && !model.apps.isEmpty) {
            Menu {
                Picker(L("Kolejność"), selection: $order) { ForEach(AppOrder.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 6) { Text(order.title).font(.system(size: 13)); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)) }
                    .padding(.horizontal, 11).frame(height: Tool.height).tool()
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().hoverable().help(L("Kolejność programów")).accessibilityLabel(L("Kolejność programów: \(order.title)"))
        } content: {
            Columns {
                if model.apps.isEmpty { Working(text: L("Szukam programów…")) } else {
                    List(shown, selection: $model.app) { a in
                        SideRow(title: a.name, caption: subtitle(a)) { Image(nsImage: icon(a.path)).resizable() } trailing: {
                            if let f = model.facts[a.path] { Text(bytes(f.size)).font(.note).monospacedDigit().foregroundStyle(.secondary).fixedSize() }
                        }
                        .tag(a)
                    }
                    .listStyle(.inset)
                }
            } detail: { detail }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { SelectionBar(model: model, screen: .apps, action: L("Odinstaluj…")) }
    }

    private var shown: [AppInfo] {
        order.sort(model.search.isEmpty ? model.apps : model.apps.filter { $0.name.localizedCaseInsensitiveContains(model.search) }, model.ranking)
    }

    private func subtitle(_ a: AppInfo) -> String {
        func ago(_ d: Date) -> String { d.formatted(.relative(presentation: .named)) }
        if order == .added, let d = a.added { return L("Dodany \(ago(d))") }
        if a.isHidden { return L("Ukryty w folderze danych") }
        if let d = a.lastUsed { return L("Użyty \(ago(d))") }
        // macOS nie zna daty użycia: mówimy wprost, że to tylko ślad w danych.
        guard let f = model.facts[a.path] else { return a.version.isEmpty ? " " : L("Wersja \(a.version)") }
        return f.touched.map { L("Dane zmienione \(ago($0))") } ?? L("Brak śladów użycia")
    }

    @ViewBuilder private var detail: some View {
        if let a = model.app {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(nsImage: icon(a.path)).resizable().frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.name).font(.title2.weight(.semibold)).lineLimit(1)
                        Text([a.version.isEmpty ? nil : L("Wersja \(a.version)"), a.bundleID].compactMap { $0 }.joined(separator: " · ")).font(.callout).foregroundStyle(.secondary).lineLimit(1).textSelection(.enabled)
                    }
                    Spacer()
                    if !model.appFiles.isEmpty { Text(bytes(model.appFiles.reduce(0) { $0 + $1.size.total })).font(.title3).monospacedDigit().foregroundStyle(.secondary) }
                }
                .padding(16)
                Divider().padding(.horizontal, 14)
                if model.isReadingApp { Working(text: L("Szukam plików programu…")) } else {
                    let free = model.appFiles.filter { $0.isSelectable && $0.warning == nil }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            if free.count > 1 {
                                // Trzy stany: puste, częściowe (kreska) i pełne. Nie obejmuje pozycji z kłódką ani zapisów gier.
                                Toggle(sources: free.map { i in Binding(get: { model.selected.contains(i.path) }, set: { model.set(i, $0) }) }, isOn: \.self) {
                                    Text(L("Zaznacz wszystko")).font(.row).padding(.leading, 4)
                                }
                                .toggleStyle(.checkbox).hand().padding(.vertical, 10)
                                Divider()
                            }
                            ForEach(model.appFiles) { i in
                                ItemRow(model: model, item: i)
                                if i.id != model.appFiles.last?.id { Divider().padding(.leading, 64) }
                            }
                        }
                        .padding(.horizontal, 16).padding(.bottom, 8)
                    }
                }
            }
        } else {
            ContentUnavailableView(L("Wybierz program"), systemImage: "xmark.app", description: Text("Zobaczysz wszystkie jego pliki, zanim cokolwiek usuniesz."))
        }
    }
}

struct HistoryView: View {
    @ObservedObject var model: AppModel
    @StateObject private var ask = Ask()
    private final class Ask: ObservableObject { @Published var isOn = false }

    var body: some View {
        let list = operations, back = model.history.filter(model.canRestore)
        Page(model: model, screen: .history, status: model.history.isEmpty ? nil : elements(model.history.count)) {
            if model.history.isEmpty { ContentUnavailableView(L("Historia jest pusta"), systemImage: "clock.arrow.circlepath", description: Text("Tu zobaczysz wszystko, co usunie NuboClean.")) }
            else if list.isEmpty { ContentUnavailableView.search(text: model.search) }
            else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(list) { op in
                            let open = !model.search.isEmpty || (model.expanded["historia/\(op.id)"] ?? (op.id == list.first?.id)), shown = open ? op.entries : []
                            header(op, open).slice(first: true, last: shown.isEmpty)
                            ForEach(shown) { e in row(e).slice(first: false, last: e.id == shown.last?.id) }
                            Color.clear.frame(height: 14)
                        }
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ActionBar(title: back.isEmpty ? L("Nie ma nic do przywrócenia") : L("Do przywrócenia z Kosza: \(elements(back.count))"), note: back.isEmpty ? "" : bytes(back.reduce(0) { $0 + $1.bytes })) {
                Button(L("Otwórz Kosz")) { model.openTrash() }.help(L("Otwórz Kosz w Finderze"))
                Button(L("Wyczyść historię…")) { ask.isOn = true }.disabled(model.history.isEmpty)
            }
        }
        .alert(L("Wyczyścić historię?"), isPresented: $ask.isOn) {
            if back.isEmpty { Button(L("Wyczyść"), role: .destructive) { model.clearHistory(keepingTrash: false) } } else {
                Button(L("Zostaw to, co jest w Koszu")) { model.clearHistory(keepingTrash: true) }.keyboardShortcut(.defaultAction)
                Button(L("Wyczyść wszystko"), role: .destructive) { model.clearHistory(keepingTrash: false) }
            }
            Button(L("Anuluj"), role: .cancel) {}
        } message: {
            Text(L("Zniknie tylko lista. Pliki w Koszu i suma odzyskanego miejsca zostaną.") + (back.isEmpty ? "" : " " + L("Po wyczyszczeniu wszystkiego rzeczy z Kosza (\(back.count)) przywrócisz już tylko w Finderze.")))
        }
        .alert(L("Nie udało się przywrócić wszystkiego"), isPresented: Binding(get: { model.historyError != nil }, set: { if !$0 { model.historyError = nil } })) {} message: { Text(model.historyError ?? "") }
    }

    private struct Operation: Identifiable { let id: UUID; let entries: [Journal.Entry] }
    private var operations: [Operation] {
        model.operations.compactMap { op in
            let list = model.search.isEmpty ? op.entries : op.entries.filter { $0.path.localizedCaseInsensitiveContains(model.search) }
            return list.isEmpty ? nil : Operation(id: op.id, entries: list)
        }
    }

    private func header(_ op: Operation, _ open: Bool) -> some View {
        let app = op.entries.first { $0.path.hasSuffix(".app") }.map { (FS.name($0.path) as NSString).deletingPathExtension }
        return GroupHeader(title: app.map { L("Odinstalowano: \($0)") } ?? L("Sprzątanie"), caption: op.entries[0].date.formatted(date: .long, time: .shortened) + " · " + elements(op.entries.count),
                           symbol: app == nil ? "sparkles" : "minus.circle", size: bytes(op.entries.reduce(0) { $0 + $1.bytes }), open: open) { model.expanded["historia/\(op.id)"] = !open } check: {} extra: {} trailing: {
            if op.entries.count > 1, op.entries.contains(where: model.canRestore) { Button(L("Przywróć wszystko")) { model.restore(op.entries) }.controlSize(.small) }
        }
    }

    private func row(_ e: Journal.Entry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: e.restored ? "arrow.uturn.backward" : e.trash == nil || e.gone == true ? "xmark" : "trash").font(.system(size: 15, weight: .light)).foregroundStyle(.secondary).frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(FS.name(e.path)).font(.row).lineLimit(1).truncationMode(.middle)
                Text(model.short(FS.parent(e.path))).font(.note).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 1) {
                Text(bytes(e.bytes)).font(.row).monospacedDigit()
                if e.copies > 0, !e.restored { Text("zwalnia \(bytes(e.frees ?? 0)), reszta to kopia").font(.note).foregroundStyle(.secondary) }
                Text(e.restored ? L("Przywrócono") : e.trash == nil ? L("Usunięto trwale") : e.gone == true ? L("Nie ma już w Koszu") : L("W Koszu")).font(.note).foregroundStyle(.secondary)
            }
            if model.canRestore(e) { Button(L("Przywróć")) { model.restore([e]) }.controlSize(.small) }
        }
        .padding(.leading, 50).padding(.vertical, 6).help(e.path)
    }
}

struct ConfirmView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var pending: Pending

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if pending.step == .review { review } else if pending.step == .working || pending.isClean { finale } else { summary }
        }
        .padding(24).frame(width: 560, height: pending.step == .working || pending.isClean ? 410 : 500)
        .interactiveDismissDisabled().buttonStyle(NuboButton())
    }

    private var review: some View {
        let unsure = pending.items.filter { $0.confidence == .unsure && $0.warning == nil && $0.owner == nil }.count, admin = pending.items.filter(\.admin).count
        return Group {
            VStack(alignment: .leading, spacing: 4) {
                Text(pending.app.map { L("Odinstalować \($0.name)?") } ?? L("Usunąć zaznaczone pliki?")).font(.title2.weight(.semibold))
                Text(verbatim: "\(elements(pending.items.count)), " + (pending.total - pending.frees > max(1_000_000, pending.total / 10) ? L("\(bytes(pending.total)), zwolni się \(bytes(pending.frees))") : bytes(pending.total))).foregroundStyle(.secondary)
            }
            List(pending.items) { i in
                HStack {
                    Image(nsImage: icon(i.path)).resizable().frame(width: 18, height: 18)
                    Text(model.short(i.path)).font(.callout).lineLimit(1).truncationMode(.middle).help(i.path)
                    if i.confidence == .unsure { Image(systemName: "questionmark.circle").foregroundStyle(.orange).help(i.reason) }
                    Spacer()
                    Text(bytes(i.size.total)).font(.callout).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden).padding(.vertical, 6).panel()
            if unsure > 0 { Label(L("Do sprawdzenia: \(elements(unsure)). Upewnij się, że to nie są potrzebne dane."), systemImage: "questionmark.circle").font(.callout).foregroundStyle(.orange) }
            if pending.items.contains(where: { $0.warning != nil }) { Label(L("Na liście są zapisy gry. Bez nich zaczniesz ją od nowa."), systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.red) }
            let owners = Set(pending.items.compactMap(\.owner)).map { (FS.name($0) as NSString).deletingPathExtension }.sorted()
            if !owners.isEmpty { Label(owners.count == 1 ? L("\(owners[0]): program zostanie, ale zacznie od nowa, bez ustawień, kont i zapisów.") : L("\(owners.joined(separator: ", ")): programy zostaną, ale zaczną od nowa, bez ustawień, kont i zapisów."), systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            if Size.isShared(pending.total, pending.frees) {
                let twin = model.appFiles.first { a in pending.app != nil && !pending.items.contains { $0.path == a.path } && pending.items.contains { $0.size.shares(with: a.size) } }
                Label(twin.map { L("Część danych ma drugą kopię w \(FS.name($0.path)). To miejsce wróci dopiero po usunięciu obu.") } ?? L("Część danych ma drugą kopię w innym miejscu na dysku. To miejsce wróci dopiero po usunięciu obu."), systemImage: "square.on.square").font(.callout).foregroundStyle(.secondary)
            }
            if admin > 0 { Label(L("macOS zapyta raz o hasło administratora."), systemImage: "lock.shield").font(.callout).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button(L("Anuluj"), role: .cancel) { model.close(pending) }.keyboardShortcut(.cancelAction)
                Button(L("Przenieś do Kosza")) { model.confirm(pending, .trash) }.prominent().keyboardShortcut(.defaultAction)
                Button(role: .destructive) { model.confirm(pending, .permanent) } label: { Text(L("Usuń trwale")) }.buttonStyle(NuboButton(kind: .danger))
                    .help(L("Z pominięciem Kosza. Tego nie da się cofnąć."))
            }
            .controlSize(.large)
        }
    }

    /// Jedna plansza na całe usuwanie: w trakcie pliki wpadają do kosza, na końcu kosz się zamyka.
    private var finale: some View {
        let busy = pending.step == .working, count = elements(busy ? pending.items.count : pending.outcomes.count)
        // Liczy się to, co się stało, a nie to, co wybrano.
        let kept = pending.outcomes.filter { $0.status != .deleted }.count, toTrash = !busy && kept > 0
        let gone = pending.app.flatMap { a in pending.items.contains { $0.path == a.path } ? a.name : nil }
        let title = busy ? (pending.asking ? L("Podaj hasło w oknie macOS") : L("Sprzątam…")) : gone.map { L("Odinstalowano: \($0)") } ?? L("Posprzątane")
        let note = busy ? (pending.asking ? L("Wystarczy raz, dla wszystkich plików") : count) : !toTrash ? L("\(count) usunięto trwale")
            : kept == pending.outcomes.count ? L("\(count) w Koszu. Miejsce zwolni się po jego opróżnieniu.") : L("\(count), z czego \(kept) w Koszu")
        let twins = busy ? 0 : pending.doneBytes - pending.doneFrees
        let extra = Size.isShared(pending.doneBytes, pending.doneFrees) && !busy ? "\n" + L("\(bytes(twins)) ma drugą kopię na dysku, więc tego miejsca nie przybędzie.") : ""
        return Group {
            FinaleView(icons: pending.icons, start: pending.began, end: busy ? nil : pending.finished, settled: pending.settled, held: pending.asking, title: title, size: pending.asking ? pending.frees : pending.doneFrees, note: note + extra)
            Spacer(minLength: 0)
            HStack {
                if toTrash { Button(L("Otwórz Kosz")) { model.openTrash() } }
                Button(L("Gotowe")) { model.close(pending) }.prominent().keyboardShortcut(.defaultAction)
            }
            .controlSize(.large).frame(maxWidth: .infinity)
            .opacity(busy ? 0 : 1).disabled(busy).accessibilityHidden(busy)
        }
    }

    private var summary: some View {
        let done = pending.outcomes.filter(\.isDone), left = pending.outcomes.filter { !$0.isDone }, waiting = pending.waiting
        let size = done.reduce(0) { $0 + $1.item.size.total }
        return Group {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.circle.fill").font(.largeTitle).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 3) {
                    Text(done.isEmpty ? L("Nic nie usunięto") : (pending.mode == .trash ? L("Przeniesiono do Kosza: \(elements(done.count)), \(bytes(size))") : L("Usunięto: \(elements(done.count)), \(bytes(size))"))).font(.title3.weight(.semibold))
                    if pending.mode == .trash, !done.isEmpty { Text(L("Miejsce zwolni się dopiero po opróżnieniu Kosza.")).foregroundStyle(.secondary) }
                }
            }
            List(left, id: \.item.id) { o in
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.short(o.item.path)).font(.callout).lineLimit(1).truncationMode(.middle).help(o.item.path)
                    Text(reason(o.status)).font(.note).foregroundStyle(.secondary)
                }
            }
            .listStyle(.plain).scrollContentBackground(.hidden).padding(.vertical, 6).panel()
            HStack {
                if pending.mode == .trash, !done.isEmpty { Button(L("Otwórz Kosz")) { model.openTrash() } }
                Spacer()
                if waiting.isEmpty { Button(L("Gotowe")) { model.close(pending) }.prominent().keyboardShortcut(.defaultAction) } else {
                    Button(L("Zostaw")) { model.close(pending) }.keyboardShortcut(.cancelAction)
                    Button(L("Podaj hasło…")) { model.retry(pending) }.prominent().keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
        }
    }

    private func reason(_ s: Outcome.Status) -> String {
        switch s {
        case .needsAdmin: L("Nie podano hasła administratora")
        case .skipped(let w), .failed(let w): w
        default: ""
        }
    }
}
