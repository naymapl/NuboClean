import Foundation

/// To, co o programie wiadomo dopiero po przejrzeniu jego plików.
public struct AppFacts: Sendable, Equatable {
    /// Program razem ze wszystkimi swoimi plikami.
    public var size: Int64
    /// Ostatnia zmiana w danych programu. Zastępuje datę użycia, gdy macOS jej nie zna.
    public var touched: Date?
    public init(size: Int64, touched: Date?) { self.size = size; self.touched = touched }
}

public enum AppOrder: String, CaseIterable, Sendable {
    case name, size, oldest, newest, added

    public func sort(_ apps: [AppInfo], _ facts: [String: AppFacts]) -> [AppInfo] {
        func used(_ a: AppInfo) -> Date { a.lastUsed ?? facts[a.path]?.touched ?? .distantPast }
        func by<T: Comparable>(_ key: (AppInfo) -> T, _ first: (T, T) -> Bool) -> [AppInfo] {
            apps.map { ($0, key($0)) }.sorted {
                if $0.1 != $1.1 { return first($0.1, $1.1) }
                let names = $0.0.name.localizedStandardCompare($1.0.name)
                return names == .orderedSame ? $0.0.path < $1.0.path : names == .orderedAscending
            }.map(\.0)
        }
        switch self {
        case .name: return by({ _ in 0 }, <)
        case .size: return by({ facts[$0.path]?.size ?? -1 }, >)
        // Bez żadnego śladu użycia: pierwsze wśród dawno nieużywanych, ostatnie wśród świeżych.
        case .oldest: return by(used, <)
        case .newest: return by(used, >)
        case .added: return by({ $0.added ?? .distantPast }, >)
        }
    }
}

extension DiskScanner {
    public func facts(of app: AppInfo, in inventory: Inventory) -> AppFacts {
        let files = files(of: app, in: inventory)
        return AppFacts(size: files.reduce(0) { $0 + $1.size.total },
                        touched: files.filter { $0.kind != .app && $0.confidence == .sure }.compactMap(\.size.newest).max())
    }
}
