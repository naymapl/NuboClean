import AppKit
import SwiftUI
import CleanCore

func bytes(_ n: Int64) -> String { n.formatted(.byteCount(style: .file, spellsOutZero: false)) }

/// Polska odmiana: 1 element, 2 elementy, 5 elementów. Po angielsku są dwie formy, zapisane w tłumaczeniach jako „item|items”.
func plural(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
    let key = [one, few, many].joined(separator: "|"), forms = Bundle.main.localizedString(forKey: key, value: key, table: nil).split(separator: "|")
    if forms.count == 2 { return "\(n) \(forms[n == 1 ? 0 : 1])" }
    let t = n % 100, u = n % 10
    return "\(n) " + (n == 1 ? one : (2...4).contains(u) && !(12...14).contains(t) ? few : many)
}
func elements(_ n: Int) -> String { plural(n, "element", "elementy", "elementów") }

@MainActor private var iconCache: [String: NSImage] = [:]
@MainActor func icon(_ path: String) -> NSImage {
    if let i = iconCache[path] { return i }
    let i = NSWorkspace.shared.icon(forFile: path)
    iconCache[path] = i
    return i
}

/// Po aktualizacji program może mieć nową ikonę.
@MainActor func forgetIcon(_ path: String) { iconCache[path] = nil }

extension Font {
    static let row = Font.system(size: 14)
    static let note = Font.system(size: 12)
}

struct ItemRow: View {
    @ObservedObject var model: AppModel
    let item: Item
    /// W grupie samych chronionych rzeczy wystarczy jedna kłódka, przy jej nazwie.
    var showsLock = true

    var body: some View {
        HStack(spacing: 10) {
            if item.isSelectable {
                Toggle(isOn: Binding(get: { model.selected.contains(item.path) }, set: { _ in model.toggle(item) })) { Text(item.title) }
                    .toggleStyle(.checkbox).labelsHidden()
            } else {
                Image(systemName: "lock").font(.note).foregroundStyle(.secondary).frame(width: 16).opacity(showsLock ? 1 : 0).accessibilityLabel(L("Chronione"))
            }
            Image(nsImage: icon(item.owner ?? item.path)).resizable().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(title).font(.row).lineLimit(1).truncationMode(.middle)
                    if item.warning != nil { Tag(text: L("Zapisy gry"), color: .red) }
                    else if item.owner != nil { Tag(text: L("Zainstalowany program"), color: .blue) }
                    else if item.confidence == .unsure { Tag(text: L("Do sprawdzenia"), color: .orange) }
                    if item.admin, item.isSelectable { Tag(text: L("Hasło administratora"), color: .secondary) }
                }
                Text(caption).font(.note).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 12)
            VStack(alignment: .trailing, spacing: 1) {
                Text(item.size.unreadable && item.size.total == 0 ? "–" : bytes(item.size.total)).font(.row).monospacedDigit()
                if item.size.isShared {
                    Text("osobno zwolni \(bytes(item.size.frees))").font(.note).foregroundStyle(.secondary)
                        .help(L("Resztę miejsca dzieli z kopią w innym folderze. Wróci, gdy usuniesz obie"))
                }
            }
            Button { reveal() } label: { Image(systemName: "magnifyingglass").foregroundStyle(.tertiary) }
                .buttonStyle(.plain).padding(4).hoverable(radius: 6).padding(-4).help(L("Pokaż w Finderze")).accessibilityLabel(L("Pokaż \(item.title) w Finderze"))
        }
        .padding(.vertical, 6)
        .opacity(item.isSelectable ? 1 : 0.7)
        .contentShape(.rect).hand(item.isSelectable)
        .onTapGesture { model.toggle(item) }
        .help(item.path)
        .contextMenu {
            Button(L("Pokaż w Finderze")) { reveal() }
            Button(L("Kopiuj ścieżkę")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(item.path, forType: .string) }
        }
    }

    private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)]) }
    /// W resztkach nazwę programu widać wyżej, więc tu mówimy, co to za pliki.
    private var isTrace: Bool { item.kind == .leftover && model.section == .leftovers }
    private var title: String { isTrace ? Place.name(item.path) : item.title }
    private var caption: String {
        if isTrace { return model.short(item.path) }
        var base = item.reason.isEmpty ? model.short(item.path) : item.reason
        if item.kind == .appFile { base = FS.name(FS.parent(item.path)) + " · " + base }
        guard model.section == .explore, item.isSelectable, item.kind != .cache, let d = item.size.newest else { return base }
        return base + " · " + L("ostatnia zmiana \(d.formatted(.relative(presentation: .named)))")
    }
}

struct Tag: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text).font(.system(size: 11, weight: .medium)).foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 1).background(color.opacity(0.12), in: .capsule).fixedSize()
    }
}

/// Pasek na dole: ile zaznaczono i przycisk do podglądu.
struct SelectionBar: View {
    @ObservedObject var model: AppModel
    let screen: Screen
    var action = L("Usuń…")

    var body: some View {
        let items = model.chosen(screen), total = items.reduce(0) { $0 + $1.size.total }, frees = Size.frees(of: items.map(\.size))
        ActionBar(title: items.isEmpty ? L("Nic nie zaznaczono") : L("Zaznaczono: \(elements(items.count))"),
                  note: items.isEmpty ? "" : total - frees > max(1_000_000, total / 10) ? L("\(bytes(total)), zwolni się \(bytes(frees))") : bytes(total)) {
            if screen == .apps, model.appIsRunning {
                Text(L("Program działa")).font(.callout).foregroundStyle(.secondary)
                Button(L("Zakończ program")) { model.quitApp() }
            }
            Button(action) { model.review(screen) }.prominent().disabled(items.isEmpty || (screen == .apps && model.appIsRunning))
        }
    }
}

struct Working: View {
    let text: String
    var body: some View {
        VStack(spacing: 12) { ProgressView(); Text(text).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
