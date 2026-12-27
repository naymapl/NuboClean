import SwiftUI
import CleanCore

/// Pasek boczny: rozmyte szkło, przez które widać tapetę i okna z tyłu.
struct Sidebar: View {
    @ObservedObject var model: AppModel
    /// Zwinięty jest tak szeroki, żeby zmieściły się nad nim przyciski okna.
    static let full: CGFloat = 250, compact: CGFloat = 78

    /// Wiersz pod kursorem.
    @StateObject private var pointer = Pointer()
    private final class Pointer: ObservableObject { @Published var row: Screen? }

    var body: some View {
        VStack(spacing: 0) {
            if model.isCompact {
                SidebarButton(model: model).padding(.top, 34).padding(.bottom, 4)
            } else {
                // Na wysokości przycisków okna.
                HStack { Spacer(); SidebarButton(model: model) }.frame(height: 44).padding(.horizontal, 12)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row(L("Przegląd"), .overview)
                    header(L("Sprzątanie"))
                    row(L("Zbędne pliki"), .junk)
                    row(L("Pamięć podręczna"), .caches)
                    row(L("Duże foldery i pliki"), .explore)
                    header(L("Programy"))
                    row(L("Odinstaluj"), .apps)
                    row(L("Aktualizacje"), .updates, count: model.newVersions)
                    row(L("Resztki"), .leftovers)
                    header(L("Dziennik"))
                    row(L("Historia"), .history)
                }
                .padding(.horizontal, 10).padding(.bottom, 6)
            }
            .scrollBounceBehavior(.basedOnSize).scrollIndicators(model.isCompact ? .never : .automatic)
            if !model.isCompact { disk.padding(.top, 6) }
        }
        .ignoresSafeArea(.container, edges: .top)
        .focusable().focusEffectDisabled().onMoveCommand(perform: move)
        .background { SidebarGlass().ignoresSafeArea() }
    }

    private static let order: [Screen] = [.overview, .junk, .caches, .explore, .apps, .updates, .leftovers, .history]
    /// Strzałki w górę i w dół, jak w zwykłej liście.
    private func move(_ d: MoveCommandDirection) {
        guard d == .up || d == .down, let i = Self.order.firstIndex(of: model.section) else { return }
        let n = i + (d == .down ? 1 : -1)
        if Self.order.indices.contains(n) { model.sidebar = Self.order[n] }
    }

    @ViewBuilder private func header(_ title: String) -> some View {
        if model.isCompact { Color.clear.frame(height: 8) } else {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary.opacity(0.7)).lineLimit(1).fixedSize()
                .padding(.leading, 8).padding(.top, 14).padding(.bottom, 3).accessibilityAddTraits(.isHeader)
        }
    }

    private func row(_ title: String, _ tag: Screen, count: Int = 0) -> some View {
        let isChosen = model.section == tag, isHovered = pointer.row == tag, isCompact = model.isCompact
        return Button { model.sidebar = tag } label: {
            HStack(spacing: 10) {
                ScreenIcon(screen: tag, isChosen: isChosen)
                    .overlay(alignment: .topTrailing) { if isCompact, count > 0 { badge(count, small: true).offset(x: 9, y: -5) } }
                if !isCompact {
                    Text(title).fontWeight(isChosen ? .semibold : .regular).lineLimit(1)
                    Spacer(minLength: 4)
                    if count > 0 { badge(count, small: false) }
                }
            }
            .font(.system(size: 15)).padding(.horizontal, 8).padding(.vertical, 7).frame(maxWidth: .infinity)
            .background(.primary.opacity(isChosen ? 0.15 : isHovered ? 0.07 : 0), in: .rect(cornerRadius: 10, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain).hand()
        .onHover { inside in if inside { pointer.row = tag } else if pointer.row == tag { pointer.row = nil } }
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .help(isCompact ? title : "")
        .accessibilityElement(children: .ignore).accessibilityLabel(count > 0 ? L("\(title), nowe: \(count)") : title)
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton).accessibilityAction { model.sidebar = tag }
    }

    /// Jak nieprzeczytane wiadomości: ma rzucać się w oczy także na zaznaczonym wierszu.
    private func badge(_ count: Int, small: Bool) -> some View {
        Text(small && count > 99 ? "99+" : "\(count)").font(.system(size: small ? 10 : 12, weight: .bold)).monospacedDigit().foregroundStyle(.white).fixedSize()
            .padding(.horizontal, small ? 4 : 6).frame(minWidth: small ? 16 : 21, minHeight: small ? 16 : 21).background(.red, in: .capsule)
    }

    /// Ile zostało miejsca, widoczne z każdego ekranu.
    @ViewBuilder private var disk: some View {
        if model.mac.total > 0 {
            Button { model.sidebar = .overview } label: {
                VStack(alignment: .leading, spacing: 7) {
                    Text("\(bytes(model.mac.free)) wolnego").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    GeometryReader { g in
                        Capsule().fill(.primary.opacity(0.12)).overlay(alignment: .leading) {
                            Capsule().fill(LinearGradient(colors: [Color(red: 0.27, green: 0.55, blue: 0.99), Color(red: 0.60, green: 0.38, blue: 0.97)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(6, g.size.width * Double(model.mac.used) / Double(model.mac.total)))
                        }
                    }
                    .frame(height: 6)
                    Text(L("z \(bytes(model.mac.total)) na dysku")).font(.note).foregroundStyle(.secondary)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.primary.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))
                .contentShape(.rect)
            }
            .buttonStyle(.plain).hoverable(radius: 12).padding(.horizontal, 10).padding(.bottom, 10)
            .accessibilityElement(children: .combine).help(L("Pokaż przegląd"))
        }
    }
}

/// Standardowe tło paska prawie nic nie przepuszcza, a w nieaktywnym oknie robi się szare. To zostaje szklane.
/// Przy włączonym „Zmniejsz przezroczystość” macOS sam zamienia je na jednolite.
private struct SidebarGlass: View {
    @Environment(\.colorScheme) private var scheme
    private let veil = 0.58, dim = 0.7
    var body: some View {
        let strength = scheme == .dark ? 0.16 : 0.10
        // Bez tej warstwy jasna tapeta gasiłaby biały tekst w trybie ciemnym, a ciemne okno z tyłu czarny tekst w jasnym.
        Backdrop().overlay(scheme == .dark ? Color.black.opacity(dim) : .white.opacity(veil)).overlay {
            LinearGradient(colors: [.blue.opacity(strength), .purple.opacity(strength)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }

    private struct Backdrop: NSViewRepresentable {
        func makeNSView(context: Context) -> NSVisualEffectView {
            let v = NSVisualEffectView()
            v.material = .hudWindow
            v.blendingMode = .behindWindow
            v.state = .active
            return v
        }
        func updateNSView(_ v: NSVisualEffectView, context: Context) {}
    }
}
