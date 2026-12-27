import SwiftUI
import CleanCore

/// Okno aktualizacji samego NuboClean, takie jak w Nubo i NuboScroll.
struct OwnUpdateView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let step = model.own.flatMap { model.installs[$0.path] }
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title(step)).font(.title3.weight(.semibold))
                    Text(caption(step)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if model.isCheckingOwn { ProgressView().controlSize(.small) }
            }
            if let u = model.own, !model.isCheckingOwn {
                if let step, step.isActive {
                    if case .downloading(let p) = step { ProgressView(value: p) } else { ProgressView().progressViewStyle(.linear) }
                } else if step == nil { notes(u) }
                buttons(u, step)
            } else {
                HStack {
                    Spacer()
                    if model.isCheckingOwn { Button(L("Anuluj")) { model.showsOwn = false }.keyboardShortcut(.cancelAction) }
                    else { Button("OK") { model.showsOwn = false }.prominent().keyboardShortcut(.defaultAction) }
                }
            }
        }
        .padding(22).frame(width: 500).buttonStyle(NuboButton())
    }

    private func title(_ step: AppModel.Install?) -> String {
        if model.isCheckingOwn { return L("Sprawdzanie aktualizacji") }
        guard let u = model.own else { return model.ownFailed ? L("Nie udało się sprawdzić") : L("Masz najnowszą wersję") }
        switch step {
        case nil: return L("NuboClean \(u.release?.version ?? "") jest gotowy")
        case .failed: return L("Nie udało się zaktualizować")
        case .done: return L("Zaktualizowano")
        default: return L("Aktualizowanie")
        }
    }

    private func caption(_ step: AppModel.Install?) -> String {
        if model.isCheckingOwn { return L("Łączenie z GitHubem…") }
        guard let u = model.own else { return model.ownFailed ? L("GitHub nie odpowiedział. Spróbuj później.") : "NuboClean \(model.version)" }
        switch step {
        case nil: return model.canReplaceOwn ? L("Masz wersję \(u.version). Program sam uruchomi się ponownie.") : L("Masz wersję \(u.version). Przenieś NuboClean do Aplikacji, żeby mógł się aktualizować.")
        case .waiting: return L("Czeka na swoją kolej")
        case .downloading, .fetching: return L("Pobieram…")
        case .checking: return L("Sprawdzam podpis…")
        case .installing: return L("Podmieniam…")
        case .failed(let why, _): return why
        case .done, .package: return L("Nowa wersja jest już na miejscu.")
        }
    }

    private func notes(_ u: AppUpdate) -> some View {
        let lines = u.release.map { Own.notes($0) } ?? []
        return ScrollView {
            Group { if lines.isEmpty { Text(L("Brak opisu zmian.")).foregroundStyle(.secondary) } else { NoteList(lines: lines) } }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: 240).fixedSize(horizontal: false, vertical: true)
        .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func buttons(_ u: AppUpdate, _ step: AppModel.Install?) -> some View {
        HStack(spacing: 8) {
            if let step, step.isActive {
                Spacer()
                Button(L("Anuluj")) { model.cancelInstall(u.path) }.keyboardShortcut(.cancelAction).disabled(step == .installing)
            } else if model.needsRestart {
                Spacer()
                Button(L("Później")) { model.showsOwn = false }.keyboardShortcut(.cancelAction)
                Button(L("Uruchom ponownie")) { model.restart() }.prominent().keyboardShortcut(.defaultAction)
            } else {
                if step == nil { Button(L("Pomiń tę wersję")) { model.skipOwn() } }
                Spacer()
                Button(L("Później")) { model.showsOwn = false }.keyboardShortcut(.cancelAction)
                if model.canReplaceOwn, step == nil {
                    Button(L("Zainstaluj")) { model.install([u]) }.prominent().keyboardShortcut(.defaultAction)
                } else {
                    Button(L("Strona wydania")) { NSWorkspace.shared.open(u.release?.page ?? Own.page); model.showsOwn = false }.prominent().keyboardShortcut(.defaultAction)
                }
            }
        }
    }
}

extension AppModel {
    static let checksOwn = "sprawdzaj-nuboclean", ownChecked = "nuboclean-sprawdzony"
    private static let ownWaiting = "nuboclean-czeka", ownSkipped = "nuboclean-pominieta"

    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    /// Program uruchomiony z Pobranych macOS trzyma w miejscu tylko do odczytu.
    var canReplaceOwn: Bool { Installer.isReplaceable(ownPath) }

    /// Raz na dobę, a po nieudanej próbie nie częściej niż co godzinę.
    func checkOwnIfDue() {
        let d = UserDefaults.standard
        guard d.object(forKey: Self.checksOwn) as? Bool ?? true, ownPath.hasSuffix(".app"), Date().timeIntervalSince(ownTried) > 3600 else { return }
        let last = d.object(forKey: Self.ownChecked) as? Date ?? .distantPast
        let isDue = !(0..<86_400).contains(Date().timeIntervalSince(last))
        // Odłożona wersja dalej liczy się w pasku bocznym, ale okno nie pokazuje się przy każdym uruchomieniu.
        if isDue || d.bool(forKey: Self.ownWaiting) { checkOwn(byUser: false, offers: isDue) }
    }

    func checkOwn(byUser: Bool, offers: Bool = true) {
        if byUser { showsOwn = true }
        guard !isCheckingOwn, !(installs[ownPath]?.isActive ?? false), !needsRestart else { return }
        isCheckingOwn = true
        ownTried = Date()
        let env = env, path = ownPath, d = UserDefaults.standard
        Task {
            let found = await Task.detached(priority: .utility) { try? await Updates(env: env).own(path) }.value
            isCheckingOwn = false
            ownFailed = found == nil
            guard let found else { if byUser { own = nil }; return }
            let isNew = found.state == .available && (byUser || d.string(forKey: Self.ownSkipped) != found.release?.version)
            if !(installs[path]?.isActive ?? false) { installs[path] = nil }
            own = isNew ? found : nil
            d.set(Date(), forKey: Self.ownChecked)
            d.set(isNew, forKey: Self.ownWaiting)
            if section == .updates { showSavedVersions() }
            if isNew, offers, pending == nil { showsOwn = true }
        }
    }

    func skipOwn() {
        UserDefaults.standard.set(own?.release?.version, forKey: Self.ownSkipped)
        UserDefaults.standard.set(false, forKey: Self.ownWaiting)
        own = nil
        showsOwn = false
    }

    /// Nowa wersja jest już na dysku. Nie przerywamy usuwania ani innych aktualizacji, a gdy któraś się nie udała, zostawiamy czas na przeczytanie dlaczego.
    func restartIfReady() {
        guard needsRestart, pending == nil, !isInstalling else { return }
        guard !installs.contains(where: { if $0.key == ownPath { false } else if case .failed = $0.value { true } else { $0.value == .package } }) else { return }
        restart()
    }

    func restart() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // Czeka, aż ta kopia się zamknie, i otwiera nową.
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; shift; exec /usr/bin/open \"$@\"", "NuboClean", "\(ProcessInfo.processInfo.processIdentifier)"]
            + (env.isTest ? ["--env", "NUBOCLEAN_TEST_ROOT=" + env.root] : []) + [ownPath]
        do { try p.run() } catch { return }   // zostaje przycisk „Uruchom ponownie”
        // Otwarte okienko nie pozwala zamknąć programu, więc najpierw je chowamy.
        showsOwn = false
        Task { try? await Task.sleep(for: .milliseconds(500)); NSApp.terminate(nil) }
    }
}
