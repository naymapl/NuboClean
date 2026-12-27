import SwiftUI
import CleanCore

extension Screen {
    /// Nazwa, ikona i kolor są te same w pasku bocznym i na górze zakładki.
    var symbol: String {
        switch self {
        case .overview: "house"
        case .junk: "trash"
        case .caches: "square.stack.3d.up"
        case .explore: "folder"
        case .apps: "xmark.app"
        case .updates: "arrow.down.circle"
        case .leftovers: "puzzlepiece.extension"
        case .history: "clock.arrow.circlepath"
        }
    }
    var color: Color {
        switch self {
        case .overview: .blue
        case .junk: .orange
        case .caches: .teal
        case .explore: .purple
        case .apps: .pink
        case .updates: .indigo
        case .leftovers: .green
        case .history: .primary.opacity(0.7)
        }
    }
    /// Jedno zdanie o tym, co tu jest.
    var about: String {
        switch self {
        case .overview: L("Stan dysku i tego Maca.")
        case .junk: L("Instalatory, pliki tymczasowe i inne rzeczy, które już swoje zrobiły.")
        case .caches: L("Programy odtworzą te pliki same, gdy będą ich potrzebować.")
        case .explore: L("Co zajmuje najwięcej miejsca. Nic nie zaznacza się samo.")
        case .apps: L("Usuwa program razem z jego plikami.")
        case .updates: L("Nowe wersje programów i pakietów Homebrew.")
        case .leftovers: L("Pliki po usuniętych programach. Mogą tu być zapisy gier, więc nic nie zaznacza się samo.")
        case .history: L("Co i kiedy usunięto. Rzeczy z Kosza można przywrócić.")
        }
    }
}

/// Ikona zakładki: cienka linia w jej kolorze.
struct ScreenIcon: View {
    let screen: Screen
    var size: CGFloat = 25
    /// W wybranym wierszu linia jest mocniejsza, tak jak nazwa obok.
    var isChosen = false
    var body: some View {
        Image(systemName: screen.symbol).font(.system(size: size * 0.72, weight: isChosen ? .medium : .light)).foregroundStyle(screen.color)
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Wspólny układ każdej zakładki. W jednym rzędzie, na samej górze okna: ikona, nazwa i wynik, po prawej narzędzia. Niżej karty.
struct Page<Tools: View, Content: View>: View {
    @ObservedObject var model: AppModel
    let screen: Screen
    /// Wynik zakładki. Bez niego widać jej opis.
    var status: String?
    var isBusy = false
    @ViewBuilder var tools: Tools
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 12) {
                    ScreenIcon(screen: screen, size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(screen.title).font(.system(size: 21, weight: .bold)).lineLimit(1).accessibilityAddTraits(.isHeader)
                        Text(status ?? screen.about).font(.system(size: 13)).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .help(screen.about).layoutPriority(1)
                Spacer(minLength: 8)
                tools
                if screen != .overview { SearchField(model: model) }
                Button { model.scan(screen) } label: {
                    ZStack { if isBusy { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise").font(.system(size: 13, weight: .medium)) } }
                        .frame(width: Tool.height, height: Tool.height).tool()
                }
                .buttonStyle(.plain).hoverable().disabled(model.isBusy).help(L("Skanuj ponownie (⌘R)")).accessibilityLabel(L("Skanuj ponownie"))
            }
            .frame(height: 44).padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 14)
            if model.env.isTest { Banner(icon: "testtube.2", text: L("Tryb próbny: sztuczne pliki w \(model.env.root)")).padding(.bottom, 14) }
            else if !model.fullAccess, screen != .history, screen != .updates { AccessBanner().padding(.bottom, 14) }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.container, edges: .top)
    }
}

extension Page where Tools == EmptyView {
    init(model: AppModel, screen: Screen, status: String? = nil, isBusy: Bool = false, @ViewBuilder content: () -> Content) {
        self.init(model: model, screen: screen, status: status, isBusy: isBusy, tools: { EmptyView() }, content: content)
    }
}

/// Wyszukiwarka, przełącznik i przyciski u góry: ten sam odcień i zaokrąglenie co karty.
enum Tool {
    static let height: CGFloat = 30
}

extension View {
    func tool() -> some View {
        foregroundStyle(.secondary).background(.quaternary.opacity(0.7), in: .rect(cornerRadius: 10, style: .continuous)).contentShape(.rect)
    }
}

struct SearchField: View {
    @ObservedObject var model: AppModel
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary).allowsHitTesting(false)
            TextField(L("Szukaj"), text: $model.search).textFieldStyle(.plain).font(.system(size: 13)).focused($isFocused)
                .onExitCommand { model.search = ""; isFocused = false }
            if !model.search.isEmpty {
                Button { model.search = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.secondary) }
                    .buttonStyle(.plain).hand().accessibilityLabel(L("Wyczyść szukanie"))
            }
        }
        .padding(.horizontal, 10).frame(minWidth: 110, idealWidth: 180, maxWidth: 180).frame(height: Tool.height)
        // Górna połowa pola leży w pasku tytułu okna, a tam klikać dają się tylko przyciski.
        .background {
            Button { isFocused = true } label: { RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.7)).contentShape(.rect) }
                .buttonStyle(.plain).focusable(false).accessibilityHidden(true)
        }
        .overlay { if isFocused { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 1.5) } }
        .onChange(of: model.finds) { isFocused = true }
    }
}

/// Przełącznik z dwiema możliwościami.
struct Switcher: View {
    let first: String, second: String
    @Binding var isSecond: Bool
    var body: some View {
        HStack(spacing: 0) { side(first, false); side(second, true) }
            .padding(2).background(.quaternary.opacity(0.7), in: .rect(cornerRadius: 10, style: .continuous)).fixedSize()
    }
    private func side(_ title: String, _ value: Bool) -> some View {
        let isOn = isSecond == value
        return Button { isSecond = value } label: {
            Text(title).font(.system(size: 13, weight: isOn ? .medium : .regular)).foregroundStyle(isOn ? .primary : .secondary)
                .padding(.horizontal, 11).frame(height: Tool.height - 4)
                .background { if isOn { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(nsColor: .controlColor)).shadow(color: .black.opacity(0.12), radius: 1, y: 0.5) } }
                .contentShape(.rect)
        }
        .buttonStyle(.plain).hoverable(radius: 8).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct SidebarButton: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Button { withAnimation(.easeInOut(duration: 0.2)) { model.isCompact.toggle() } } label: {
            Image(systemName: "sidebar.left").font(.system(size: 15)).foregroundStyle(.secondary).frame(width: 30, height: 26).contentShape(.rect)
        }
        .buttonStyle(.plain).hoverable(radius: 8).help(model.isCompact ? L("Rozwiń pasek boczny (⌃⌘S)") : L("Zwiń pasek boczny do ikon (⌃⌘S)")).accessibilityLabel(model.isCompact ? L("Rozwiń pasek boczny") : L("Zwiń pasek boczny"))
    }
}

enum Card {
    static let radius: CGFloat = 16
    static let fill = AnyShapeStyle(.quaternary.opacity(0.45))
    /// Tu zaczynają się nazwy, a pod nimi linie między wierszami.
    static let text: CGFloat = 102
}

extension View {
    func card(_ padding: CGFloat = 18) -> some View {
        self.padding(padding).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Card.fill, in: .rect(cornerRadius: Card.radius, style: .continuous))
    }
    /// Karta wokół listy, która sama się przewija.
    func panel() -> some View {
        background(Card.fill).clipShape(.rect(cornerRadius: Card.radius, style: .continuous))
    }
    /// Jeden wiersz karty. Długie listy rysują tylko to, co widać, więc karta składa się z wierszy.
    func slice(first: Bool, last: Bool, inset: CGFloat = Card.text) -> some View {
        padding(.horizontal, 14).padding(.top, first ? 4 : 0).padding(.bottom, last ? 4 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Card.fill, in: UnevenRoundedRectangle(topLeadingRadius: first ? Card.radius : 0, bottomLeadingRadius: last ? Card.radius : 0,
                                                             bottomTrailingRadius: last ? Card.radius : 0, topTrailingRadius: first ? Card.radius : 0, style: .continuous))
            .overlay(alignment: .bottom) { if !last { Rectangle().fill(.separator.opacity(0.6)).frame(height: 1).padding(.leading, inset).padding(.trailing, 14) } }
    }
}

/// Nagłówek grupy, taki sam w każdej zakładce: strzałka, pole wyboru, ikona, nazwa i rozmiar.
struct GroupHeader<Check: View, Extra: View, Trailing: View>: View {
    let title: String
    var caption = ""
    let symbol: String
    let size: String
    let open: Bool
    let flip: () -> Void
    @ViewBuilder var check: Check
    @ViewBuilder var extra: Extra
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            Button(action: flip) {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open ? 90 : 0)).frame(width: 14, height: 28).contentShape(.rect)
            }
            .buttonStyle(.plain).hand().accessibilityLabel(open ? L("Zwiń: \(title)") : L("Rozwiń: \(title)"))
            ZStack { check }.frame(width: 16)
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 18, weight: .light)).foregroundStyle(.secondary).frame(width: 28, height: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        extra
                    }
                    if !caption.isEmpty { Text(caption).font(.note).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 12)
                Text(size).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(.secondary)
            }
            .contentShape(.rect).hand().onTapGesture(perform: flip)
            trailing
        }
        .padding(.vertical, 7)
    }
}

/// Wiersz listy po lewej w Odinstaluj i Aktualizacjach.
struct SideRow<Icon: View, Trailing: View>: View {
    let title: String
    let caption: String
    @ViewBuilder var icon: Icon
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 10) {
            icon.frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.row).lineLimit(1)
                Text(caption).font(.note).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.vertical, 4).contentShape(.rect).hand()
    }
}

/// Lista po lewej, szczegóły po prawej, każde na swojej karcie.
struct Columns<Side: View, Detail: View>: View {
    @ViewBuilder var side: Side
    @ViewBuilder var detail: Detail
    var body: some View {
        HStack(spacing: 12) {
            side.scrollContentBackground(.hidden).frame(maxHeight: .infinity).frame(width: 280).panel()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity).panel()
        }
        .padding(.horizontal, 20).padding(.bottom, 14)
    }
}

/// Pasek na dole każdej zakładki: po lewej stan, po prawej główne działanie.
struct ActionBar<Buttons: View>: View {
    let title: String
    var note = ""
    @ViewBuilder var buttons: Buttons
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.medium)).lineLimit(1)
                if !note.isEmpty { Text(note).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            buttons.controlSize(.large)
        }
        .frame(minHeight: 34).padding(.horizontal, 20).padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Rectangle().fill(.separator).frame(height: 1) }
    }
}

/// Nazwa części listy po lewej.
struct SideTitle: View {
    let text: String
    var body: some View { Text(text).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary) }
}

/// Przyciski w rzędzie, a gdy się nie mieszczą, jeden pod drugim.
struct FittingRow<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { content.fixedSize() }
            VStack(alignment: .leading, spacing: 8) { content }
        }
    }
}
