import SwiftUI
import CleanCore

/// Znak pakietu: pakiety z Terminala nie mają własnych ikon.
struct BrewIcon: View {
    var size: CGFloat = 32
    var body: some View {
        Image(systemName: "mug").font(.system(size: size * 0.5)).foregroundStyle(.secondary)
            .frame(width: size, height: size).background(.quaternary.opacity(0.6), in: .rect(cornerRadius: size * 0.24)).accessibilityHidden(true)
    }
}

/// Pakiety Homebrew na liście aktualizacji.
struct BrewSection: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let list = (model.packages + model.upgraded).filter { model.search.isEmpty || $0.name.localizedCaseInsensitiveContains(model.search) }
        let waiting = model.packages.filter { !$0.isPinned }.count
        if model.hasBrew, model.search.isEmpty || !list.isEmpty {
            SwiftUI.Section {
                if let e = model.brewError { Label(e, systemImage: "exclamationmark.triangle").font(.note).foregroundStyle(.orange).padding(.vertical, 4) }
                if list.isEmpty {
                    if model.isCheckingBrew { note(L("Sprawdzam pakiety…")) }
                    else if let b = model.brew { Label(L("Aktualne, \(plural(b.count, "pakiet", "pakiety", "pakietów"))"), systemImage: "checkmark.circle.fill").font(.row).foregroundStyle(.green).padding(.vertical, 6) }
                    else if model.brewError == nil { note(L("Nie sprawdzono")) }
                }
                ForEach(list) { row($0) }
            } header: {
                HStack(spacing: 6) {
                    SideTitle(text: waiting == 0 ? "Homebrew" : "Homebrew: \(waiting)")
                    if model.isCheckingBrew { ProgressView().controlSize(.mini) }
                }
            }
        }
    }

    private func note(_ s: String) -> some View { Text(s).font(.row).foregroundStyle(.secondary).padding(.vertical, 6) }

    private func row(_ p: BrewPackage) -> some View {
        SideRow(title: p.title, caption: model.installs[p.id] == .done ? L("Wersja \(p.latest)") : "\(p.installed) → \(p.latest)") { BrewIcon() } trailing: {
            if p.isPinned { Image(systemName: "pin").foregroundStyle(.secondary).help(L("Przypięty w Homebrew")) } else { InstallMark(step: model.installs[p.id]) }
        }
        .tag(p.id)
    }
}

struct BrewDetail: View {
    @ObservedObject var model: AppModel
    let package: BrewPackage

    var body: some View {
        let p = package, step = model.installs[p.id]
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    BrewIcon(size: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(p.title).font(.title2.weight(.semibold)).lineLimit(1)
                        if step == .done { Label(L("Wersja \(p.latest) jest aktualna"), systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                        else { VersionChange(old: p.installed, new: p.latest) }
                    }
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 10) {
                    if let step, step.isActive {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(step == .waiting ? L("Czeka na swoją kolej") : step == .installing ? L("Instaluję…") : L("Pobieram…"))
                                if step == .waiting { ProgressView(value: 0) } else { ProgressView().progressViewStyle(.linear) }
                            }
                            .font(.callout).frame(maxWidth: 360)
                            if step != .installing { Button(L("Anuluj")) { model.cancelInstall(p.id) } }
                        }
                    } else {
                        FittingRow {
                            if !p.isPinned, step != .done { Button(L("Aktualizuj")) { model.requestInstall([], [p]) }.prominent().disabled(model.isCheckingBrew) }
                            if case .failed = step {
                                Button(L("Kopiuj polecenie")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(p.command, forType: .string) }.help(p.command)
                            }
                            if let u = p.page { Button(L("Strona programu")) { NSWorkspace.shared.open(u) }.help(u.absoluteString) }
                        }
                        .controlSize(.large)
                        switch step {
                        case .failed(let why, _): Label(why, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange).textSelection(.enabled)
                        case .done: Label(L("Zaktualizowano. Stara wersja została usunięta."), systemImage: "checkmark.circle").font(.callout).foregroundStyle(.secondary)
                        default: Text(p.isPinned ? L("Ten pakiet jest przypięty, więc Homebrew zostawia go w obecnej wersji. Odepniesz go poleceniem brew unpin \(p.title).") : L("Aktualizuje go Homebrew. Razem z nim mogą się zaktualizować pakiety, które od niego zależą.")).font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                Text(L("Źródło: Homebrew") + " · " + (p.isCask ? L("program") : p.isRequested ? L("zainstalowany przez Ciebie") : L("zainstalowany jako część innego pakietu"))).font(.callout).foregroundStyle(.secondary)
                if p.about != nil || !p.neededBy.isEmpty { Divider() }
                if let a = p.about {
                    Text(L("Co to jest")).font(.title3.weight(.semibold))
                    Text(a).font(.row).textSelection(.enabled)
                }
                if !p.neededBy.isEmpty {
                    Text(L("Korzystają z niego")).font(.title3.weight(.semibold))
                    Text(p.neededBy.joined(separator: ", ")).font(.row).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct VersionChange: View {
    let old: String, new: String
    var body: some View {
        HStack(spacing: 7) {
            Text(old).foregroundStyle(.secondary)
            Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
            Text(new).fontWeight(.semibold)
        }
        .font(.system(size: 15)).monospacedDigit().accessibilityElement(children: .ignore).accessibilityLabel(L("Z wersji \(old) do \(new)"))
    }
}

/// Stan aktualizacji przy wierszu listy.
struct InstallMark: View {
    let step: AppModel.Install?
    var body: some View {
        switch step {
        case .waiting: Image(systemName: "clock").foregroundStyle(.secondary).help(L("Czeka na swoją kolej"))
        case .downloading(let p): ProgressView(value: p).progressViewStyle(.circular).controlSize(.small)
        case .fetching, .checking, .installing: ProgressView().controlSize(.small)
        case .done: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help(L("Zaktualizowano"))
        case .failed(let why, _): Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(why)
        case .package, nil: EmptyView()
        }
    }
}
