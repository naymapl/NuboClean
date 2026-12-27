import SwiftUI
import CleanCore

struct UpdatesView: View {
    @ObservedObject var model: AppModel
    @AppStorage("pokaz-aktualne") private var showCurrent = false
    @AppStorage("pokaz-nieznane") private var showUnknown = false

    var body: some View {
        let ready = model.updatable, packages = model.upgradable, count = ready.count + packages.count, new = model.newVersions
        Page(model: model, screen: .updates, status: model.isBusy ? "Sprawdzam…" : model.updatesDate.map { "Sprawdzono \($0.formatted(.relative(presentation: .named)))" }, isBusy: model.isBusy && !model.updates.isEmpty) {
            VStack(spacing: 0) {
                if let e = model.updatesError, !model.updates.isEmpty { Banner(icon: "wifi.slash", text: e).padding(.bottom, 12) }
                Columns {
                    if !model.updates.isEmpty { list }
                    else if model.isBusy { Working(text: "Sprawdzam wersje programów…") }
                    else { ContentUnavailableView("Nie sprawdzono", systemImage: "wifi.slash", description: Text(model.updatesError ?? "Kliknij odświeżanie w prawym górnym rogu.")) }
                } detail: { detail }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ActionBar(title: model.isInstalling ? "Aktualizuję…" : new == 0 ? "Wszystko aktualne" : "Do aktualizacji: \(new)") {
                Button(count > 1 ? "Aktualizuj wszystkie (\(count))" : "Aktualizuj") { model.requestInstall(ready, packages) }.prominent()
                    .disabled(count == 0 || model.isInstalling || model.isBusy || model.isCheckingBrew)
                    .help("Bez programów z App Store i tych, które wymagają hasła")
            }
        }
        .alert(item: $model.toQuit) { q in
            Alert(title: Text("Zamknąć na czas aktualizacji?"),
                  message: Text("Otwarte: \(q.names.joined(separator: ", ")). Zapisz w nich swoją pracę. Każdy zamknę dopiero po pobraniu nowej wersji i otworzę z powrotem."),
                  primaryButton: .default(Text("Zamknij i aktualizuj")) { model.install(q.updates, q.packages) }, secondaryButton: .cancel(Text("Anuluj")))
        }
    }

    private func pick(_ test: (AppUpdate.State) -> Bool) -> [AppUpdate] {
        model.updates.filter { test($0.state) && (model.search.isEmpty || $0.name.localizedCaseInsensitiveContains(model.search)) }
    }

    private var list: some View {
        let new = pick { $0 == .available }, current = pick { $0 == .current }
        let unknown = pick { if case .unknown = $0 { true } else { false } }
        return List(selection: $model.update) {
            SwiftUI.Section {
                if new.isEmpty { Label("Wszystko aktualne", systemImage: "checkmark.circle.fill").font(.row).foregroundStyle(.green).padding(.vertical, 6) }
                ForEach(new) { row($0) }
            } header: { SideTitle(text: "Programy: \(new.count)") }
            BrewSection(model: model)
            fold("Aktualne: \(current.count)", current, $showCurrent)
            fold("Nie da się sprawdzić: \(unknown.count)", unknown, $showUnknown)
        }
        .listStyle(.inset)
    }

    @ViewBuilder private func fold(_ title: String, _ items: [AppUpdate], _ open: Binding<Bool>) -> some View {
        if !items.isEmpty {
            // Podczas szukania wyniki nie mogą chować się w zwiniętej grupie.
            let isOpen = open.wrappedValue || !model.search.isEmpty
            SwiftUI.Section {
                if isOpen { ForEach(items) { row($0) } }
            } header: {
                Button { open.wrappedValue.toggle() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).rotationEffect(.degrees(isOpen ? 90 : 0))
                        SideTitle(text: title)
                        Spacer()
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain).hand()
            }
        }
    }

    private func row(_ u: AppUpdate) -> some View {
        SideRow(title: u.name, caption: u.state == .available ? "\(u.version) → \(u.release?.version ?? "")" : u.version.isEmpty ? " " : "Wersja \(u.version)") {
            Image(nsImage: icon(u.path)).resizable()
        } trailing: { InstallMark(step: model.installs[u.path]) }
        .tag(u.path)
    }

    // MARK: Szczegóły

    @ViewBuilder private var detail: some View {
        if let u = model.updates.first(where: { $0.path == model.update }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) {
                        Image(nsImage: icon(u.path)).resizable().frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(u.name).font(.title2.weight(.semibold)).lineLimit(1)
                            state(u)
                        }
                        Spacer(minLength: 0)
                    }
                    if u.release?.byName == true, u.state == .available {
                        Label("Dopasowane tylko po nazwie. Podmienię program tylko wtedy, gdy podpis twórcy się zgadza.", systemImage: "questionmark.circle").font(.callout).foregroundStyle(.orange)
                    }
                    buttons(u)
                    if let r = u.release { facts(r) }
                    if model.addresses[u.path] != nil || canAsk(u) { GitHubField(model: model, update: u).id(u.path) }
                    if u.release != nil { notes(u) }
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
        } else if let p = (model.packages + model.upgraded).first(where: { $0.id == model.update }) {
            BrewDetail(model: model, package: p)
        } else {
            ContentUnavailableView("Wybierz program", systemImage: "arrow.down.circle", description: Text("Zobaczysz, co nowego jest w najnowszej wersji."))
        }
    }

    /// Programy macOS i z App Store mają swoje źródło.
    private func canAsk(_ u: AppUpdate) -> Bool {
        guard case .unknown = u.state else { return false }
        return !FS.exists(u.path + "/Contents/_MASReceipt/receipt") && !(model.apps.first { $0.path == u.path }?.isApple ?? false)
    }

    @ViewBuilder private func state(_ u: AppUpdate) -> some View {
        switch u.state {
        case .available:
            VersionChange(old: u.version, new: u.release?.version ?? "")
        case .current: Label("Wersja \(u.version) jest aktualna", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .unknown(let why): Text((u.version.isEmpty ? "" : "Wersja \(u.version) · ") + why).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func buttons(_ u: AppUpdate) -> some View {
        let r = u.release, step = model.installs[u.path], isNew = u.state == .available
        VStack(alignment: .leading, spacing: 10) {
            if let step, step.isActive { working(u, step) } else {
                FittingRow {
                    if isNew, let id = r?.storeID {
                        Button("Otwórz w App Store") { open("macappstore://apps.apple.com/app/id\(id)") }.prominent()
                    } else if isNew, u.proof == .none, model.cask(for: u) == nil, let d = r?.download {
                        Button("Pobierz w przeglądarce") { NSWorkspace.shared.open(d) }.prominent().help(d.absoluteString)
                    } else if isNew, r?.download != nil {
                        Button("Aktualizuj") { model.requestInstall([u]) }.prominent()
                    }
                    if case .failed(_, suspicious: false) = step, let d = r?.download { Button("Pobierz w przeglądarce") { NSWorkspace.shared.open(d) }.help(d.absoluteString) }
                    Button("Otwórz program") { NSWorkspace.shared.open(URL(fileURLWithPath: u.path)) }
                    if let p = r?.page { Button("Strona programu") { NSWorkspace.shared.open(p) }.help(p.absoluteString) }
                }
                .controlSize(.large)
                switch step {
                case .failed(let why, _): Label(why, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
                case .package: Label("Otworzyłem instalator macOS. Dokończ w jego oknie, a potem wróć tutaj.", systemImage: "shippingbox").font(.callout).foregroundStyle(.secondary)
                case .done: Label("Zaktualizowano. Stara wersja została usunięta.", systemImage: "checkmark.circle").font(.callout).foregroundStyle(.secondary)
                default:
                    if isNew {
                        Text(model.cask(for: u) != nil ? "Ten program jest z Homebrew, więc zaktualizuje go Homebrew." : r?.storeID == nil && u.proof == .none ? "Ten program nie ma stałego podpisu twórcy, więc nie mogę sprawdzić, od kogo jest nowa wersja. Zainstaluj ją ręcznie." : u.proof == .checksum && Installer.isReplaceable(u.path) ? "Nowa wersja zastąpi starą, gdy zgodzi się suma kontrolna z GitHuba. Program nie ma stałego podpisu twórcy, więc macOS może potem ponownie zapytać o jego uprawnienia." : r?.storeID != nil ? "Programy z App Store może aktualizować tylko App Store." : Installer.isReplaceable(u.path) ? "Nowa wersja zastąpi starą, gdy potwierdzę, że jest od tego samego twórcy." : "Ten program instaluje się przez okno macOS, które zapyta o hasło.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func working(_ u: AppUpdate, _ step: AppModel.Install) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                switch step {
                case .downloading(let p):
                    Text("Pobieram" + (u.release?.size.map { " \(bytes(Int64(Double($0) * p))) z \(bytes($0))" } ?? " \(Int(p * 100))%")).monospacedDigit()
                    ProgressView(value: p)
                case .fetching: Text("Pobieram przez Homebrew…"); ProgressView().progressViewStyle(.linear)
                case .checking: Text("Sprawdzam podpis twórcy…"); ProgressView().progressViewStyle(.linear)
                case .installing: Text("Podmieniam…"); ProgressView().progressViewStyle(.linear)
                default: Text("Czeka na swoją kolej"); ProgressView(value: 0)
                }
            }
            .font(.callout).frame(maxWidth: 360)
            if step != .installing { Button("Anuluj") { model.cancelInstall(u.path) } }
        }
    }

    private func open(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }

    private func facts(_ r: Release) -> some View {
        let from = switch r.source { case .appStore: "App Store"; case .developer: "serwer twórcy"; case .homebrew: "katalog Homebrew"; case .github: "GitHub" + (r.repo.map { ", \($0)" } ?? "") }
        return Text([r.date.map { "Wydana \($0.formatted(date: .long, time: .omitted))" }, r.size.map(bytes), "Źródło: \(from)"].compactMap { $0 }.joined(separator: " · "))
            .font(.callout).foregroundStyle(.secondary)
    }

    @ViewBuilder private func notes(_ u: AppUpdate) -> some View {
        Divider()
        Text("Co nowego").font(.title3.weight(.semibold))
        if let lines = model.notes[u.path] {
            if lines.isEmpty { Text("Brak opisu zmian.").foregroundStyle(.secondary) } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                        switch l.style {
                        case .heading: Text(l.text).font(.headline).padding(.top, 6)
                        case .bullet: HStack(alignment: .firstTextBaseline, spacing: 8) { Text("•").foregroundStyle(.secondary); Text(l.text) }
                        case .text: Text(l.text)
                        }
                    }
                }
                .font(.row).textSelection(.enabled).frame(maxWidth: 640, alignment: .leading)
            }
        } else { ProgressView().controlSize(.small) }
    }
}
