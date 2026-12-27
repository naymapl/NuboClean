import Foundation

/// Rodzaj znaleziska. Od niego zależy, gdzie element może leżeć, żeby wolno było go ruszyć.
public enum Kind: String, Codable, Sendable {
    case cache, appCache, containerCache, devCache, systemCache
    case log, temp, installer, build, relocated, packageManager
    case app, appFile, leftover, hidden
    case bigFile
}

public enum Confidence: String, Codable, Sendable {
    case sure       // identyfikator programu albo samo położenie
    case unsure     // tylko nazwa, wspólny właściciel albo coś, co warto obejrzeć
    case locked     // chronione: widać, ale nie da się zaznaczyć
}

public struct Item: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let kind: Kind
    public var title: String
    public var confidence: Confidence
    /// Krótkie wyjaśnienie: skąd to wiadomo albo czemu zablokowane.
    public var reason: String
    /// Coś cennego, np. zapisy gry. Zaznacza się tylko osobnym kliknięciem.
    public var warning: String?
    /// Program, który jest na tym Macu i korzysta z tych danych. Bez nich zacznie od nowa.
    public var owner: String?
    public var preselected = false
    public var admin = false
    public var size = Size()
    /// Numer pliku w chwili skanowania. Przy usuwaniu musi się zgadzać.
    public var inode: UInt64 = 0
    public var device: Int32 = 0

    public var isSelectable: Bool { confidence != .locked }
    /// Folder zostaje, znika tylko zawartość.
    public var contentsOnly: Bool { kind == .containerCache }

    public static func == (a: Item, b: Item) -> Bool { a.path == b.path && a.size == b.size && a.confidence == b.confidence }
    public func hash(into h: inout Hasher) { h.combine(path) }
}

public struct Batch: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let note: String
    public let genre: Genre
    public var items: [Item]
    public init(id: String, title: String, note: String = "", genre: Genre = .unknown, items: [Item]) {
        self.id = id; self.title = title; self.note = note; self.genre = genre; self.items = items
    }
    public var total: Int64 { items.reduce(0) { $0 + $1.size.total } }
    public var newest: Date? { items.compactMap(\.size.newest).max() }
}

/// Tworzy pozycje: sprawdza ochronę, mierzy rozmiar, zapamiętuje tożsamość pliku.
struct ItemFactory: Sendable {
    let env: Env
    let guardian: Guardian
    var fullAccess = true

    /// Bez pełnego dostępu macOS pyta o każde zajrzenie do danych innych programów.
    private func isClosed(_ path: String) -> Bool {
        !fullAccess && [env.library + "/Containers", env.library + "/Group Containers"].contains { FS.isInside(path, $0) }
    }

    func make(_ path: String, _ kind: Kind, title: String? = nil, _ confidence: Confidence = .sure,
              reason: String = "", preselected: Bool = false) -> Item? {
        guard let info = FS.info(path), !info.isLink else { return nil }
        var item = Item(path: path, kind: kind, title: title ?? FS.name(path), confidence: confidence, reason: reason)
        item.inode = info.inode
        item.device = info.device
        if case .blocked(let why) = guardian.check(path, kind) {
            item.confidence = .locked
            item.reason = why
        }
        else if kind == .appFile, let why = guardian.warning(path) {
            item.confidence = .unsure
            item.warning = why
            item.reason = why
        }
        item.admin = FS.needsAdmin(path)
        item.preselected = preselected && item.confidence == .sure && !item.admin
        return item
    }

    /// Mierzy równolegle; największe na początku, puste wyrzuca na życzenie.
    func measured(_ items: [Item], minimum: Int64 = 0) -> [Item] {
        guard !items.isEmpty else { return [] }
        let box = Box([Size](repeating: Size(), count: items.count))
        DispatchQueue.concurrentPerform(iterations: items.count) { i in
            var s = Size()
            if isClosed(items[i].path) { s.unreadable = true } else { s = Size.measure(items[i].path) }
            box.lock.withLock { box.value[i] = s }
        }
        return zip(items, box.value).map { item, s in
            var item = item
            item.size = s
            return item
        }
        .filter { $0.size.total >= minimum || $0.size.unreadable }
        .sorted { $0.size.total == $1.size.total ? $0.title < $1.title : $0.size.total > $1.size.total }
    }
}

final class Box<T>: @unchecked Sendable {
    var value: T
    let lock = NSLock()
    init(_ v: T) { value = v }
}
