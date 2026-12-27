import Foundation

/// Cienka warstwa nad systemem plików. Wszystko przez lstat: dowiązań nie śledzimy.
public enum FS {
    public struct Info: Sendable {
        public let device: Int32, inode: UInt64, mode: mode_t, owner: uid_t, flags: UInt32
        public let modified: Date, bytes: Int64
        public var isDirectory: Bool { mode & S_IFMT == S_IFDIR }
        public var isFile: Bool { mode & S_IFMT == S_IFREG }
        public var isLink: Bool { mode & S_IFMT == S_IFLNK }
    }

    public static func info(_ path: String) -> Info? {
        var s = stat()
        guard lstat(path, &s) == 0 else { return nil }
        return Info(device: s.st_dev, inode: s.st_ino, mode: s.st_mode, owner: s.st_uid, flags: s.st_flags,
                    modified: Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec)), bytes: Int64(s.st_blocks) * 512)
    }

    public static func exists(_ path: String) -> Bool { info(path) != nil }
    public static func isDirectory(_ path: String) -> Bool { info(path)?.isDirectory ?? false }

    /// Plik jest tylko w chmurze, na dysku nie ma jego treści (SF_DATALESS).
    static let dataless: UInt32 = 0x4000_0000
    /// Folder, który Finder pokazuje jak jeden plik.
    static func isPackage(_ path: String) -> Bool {
        guard !(path as NSString).pathExtension.isEmpty else { return false }
        return (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
    }

    /// Zawartość folderu albo pusta lista, gdy nie ma dostępu.
    public static func list(_ path: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []).filter { $0 != ".DS_Store" && $0 != ".localized" }.sorted()
    }

    public static func real(_ path: String) -> String? {
        guard let p = realpath(path, nil) else { return nil }
        defer { free(p) }
        return String(cString: p)
    }

    public static func parent(_ path: String) -> String { (path as NSString).deletingLastPathComponent }
    public static func name(_ path: String) -> String { (path as NSString).lastPathComponent }

    /// Porównywanie ścieżek jak na domyślnym APFS: bez wielkości liter i różnic w zapisie znaków.
    public static func key(_ path: String) -> String { path.precomposedStringWithCanonicalMapping.lowercased() }
    public static func isInside(_ path: String, _ folder: String) -> Bool { key(path).hasPrefix(key(folder) + "/") }

    /// Czy przeniesienie wymaga hasła administratora.
    public static func needsAdmin(_ path: String) -> Bool {
        guard let me = info(path) else { return false }
        let up = parent(path), uid = getuid()
        if access(up, W_OK) != 0 { return true }
        if let p = info(up), p.mode & S_ISVTX != 0, me.owner != uid, p.owner != uid { return true }
        return me.isDirectory && me.owner != uid && access(path, W_OK) != 0
    }

    /// Czy w środku jest cudzy folder, którego zawartości sami nie usuniemy.
    public static func holdsForeign(_ path: String) -> Bool {
        guard isDirectory(path), let name = strdup(path) else { return false }
        defer { free(name) }
        var names: [UnsafeMutablePointer<CChar>?] = [name, nil]
        guard let tree = fts_open(&names, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return false }
        defer { fts_close(tree) }
        let uid = getuid()
        while let e = fts_read(tree) {
            guard Int32(e.pointee.fts_info) == FTS_D, e.pointee.fts_statp.pointee.st_uid != uid else { continue }
            if access(e.pointee.fts_path, W_OK) != 0 { return true }
        }
        return false
    }

    /// Elementy zablokowane przez macOS (SIP) lub znacznikiem „chroniony”. Nie usunie ich nawet administrator.
    public static func isLocked(_ path: String) -> Bool {
        guard let i = info(path) else { return false }
        let restricted: UInt32 = 0x0008_0000 // SF_RESTRICTED
        if i.flags & (restricted | UInt32(SF_IMMUTABLE) | UInt32(UF_IMMUTABLE)) != 0 { return true }
        return getxattr(path, "com.apple.rootless", nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    /// Czy w środku jest zamontowany inny dysk (np. obraz albo udział sieciowy).
    public static func containsMount(_ path: String) -> Bool {
        var list: UnsafeMutablePointer<statfs>?
        let n = getmntinfo(&list, MNT_NOWAIT)
        guard n > 0, let list else { return false }
        for i in 0..<Int(n) {
            let mount = withUnsafeBytes(of: list[i].f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if key(mount) == key(path) || isInside(mount, path) { return true }
        }
        return false
    }
}

/// Rozmiar elementu na dysku.
public struct Size: Sendable, Equatable {
    public var total: Int64 = 0
    /// Tyle na pewno się zwolni. Klony APFS i twarde dowiązania dzielą miejsce z innymi
    /// plikami, więc ta liczba bywa dużo mniejsza niż `total`.
    public var frees: Int64 = 0
    public var files = 0
    public var newest: Date?
    public var unreadable = false
    public init() {}

    public var isShared: Bool { Self.isShared(total, frees) }
    public static func isShared(_ total: Int64, _ frees: Int64) -> Bool { total - frees > max(1_000_000, total / 10) }
    /// Oba miejsca trzymają te same dane, zapisane na dysku raz.
    public func shares(with other: Size) -> Bool { clones.keys.contains { other.clones[$0] != nil } }

    /// Pliki, które dzielą całą zawartość z kopią gdzie indziej: ile kopii tu widać i ile jest wszystkich.
    struct Clone: Sendable, Equatable { var seen = 0; var of = 0; var bytes: Int64 = 0 }
    var clones: [UInt64: Clone] = [:]

    /// Ile zwolni się po usunięciu wszystkich naraz. Gdy znikają obie kopie, wspólne miejsce też wraca.
    public static func frees(of sizes: [Size]) -> Int64 {
        var sum: Int64 = 0, all: [UInt64: Clone] = [:]
        for s in sizes {
            sum += s.frees
            for (id, c) in s.clones { all[id] = Clone(seen: (all[id]?.seen ?? 0) + c.seen, of: c.of, bytes: max(all[id]?.bytes ?? 0, c.bytes)) }
        }
        return all.values.reduce(sum) { $1.seen >= $1.of ? $0 + $1.bytes : $0 }
    }

    public static func measure(_ path: String) -> Size {
        var result = Size()
        var folder: Date?
        var links: [UInt64: (seen: Int, of: Int, bytes: Int64)] = [:]
        guard let c = strdup(path) else { return result }
        defer { free(c) }
        var argv: [UnsafeMutablePointer<CChar>?] = [c, nil]
        guard let tree = fts_open(&argv, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return result }
        defer { fts_close(tree) }
        while let e = fts_read(tree) {
            switch Int32(e.pointee.fts_info) {
            case FTS_DNR, FTS_ERR, FTS_NS: result.unreadable = true
            case FTS_F, FTS_D, FTS_SL, FTS_DEFAULT:
                guard let s = e.pointee.fts_statp?.pointee else { continue }
                let bytes = Int64(s.st_blocks) * 512
                let changed = Date(timeIntervalSince1970: Double(s.st_mtimespec.tv_sec))
                guard s.st_mode & S_IFMT == S_IFREG else {
                    // Data samego folderu liczy się tylko wtedy, gdy nie ma w nim plików.
                    if folder.map({ changed > $0 }) ?? true { folder = changed }
                    continue
                }
                // .DS_Store zapisuje Finder przy oglądaniu, a nie program.
                if FS.name(String(cString: e.pointee.fts_path)) != ".DS_Store", result.newest.map({ changed > $0 }) ?? true { result.newest = changed }
                result.files += 1
                let share = bytes == 0 ? nil : sharing(e.pointee.fts_path)
                var own = min(bytes, share?.own ?? bytes)
                // Przy plikach skompresowanych przez macOS system podaje zero, choć nikt inny ich nie używa.
                if own == 0, s.st_flags & UInt32(UF_COMPRESSED) != 0, (share?.copies ?? 1) < 2 { own = bytes }
                if let share, share.copies > 1, own < bytes, s.st_nlink == 1 {
                    result.clones[share.id, default: Clone(of: share.copies, bytes: bytes - own)].seen += 1
                }
                if s.st_nlink > 1 {
                    let seen = links[s.st_ino]?.seen ?? 0
                    if seen == 0 { result.total += bytes }
                    links[s.st_ino] = (seen + 1, Int(s.st_nlink), own)
                } else {
                    result.total += bytes
                    result.frees += own
                }
            default: break
            }
        }
        if result.newest == nil { result.newest = folder }
        for l in links.values where l.seen >= l.of { result.frees += l.bytes }
        for (id, c) in result.clones where c.seen >= c.of { result.frees += c.bytes; result.clones[id] = nil }
        return result
    }

    /// Ile bajtów należy tylko do tego pliku i ile jest jego kopii APFS.
    private static func sharing(_ path: UnsafePointer<CChar>) -> (own: Int64, id: UInt64, copies: Int)? {
        var want = attrlist()
        want.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        return withUnsafeTemporaryAllocation(byteCount: 32, alignment: 8) { b in
            func ask(_ what: Int32) -> Bool {
                want.forkattr = attrgroup_t(what)
                return getattrlist(path, &want, b.baseAddress!, b.count, UInt32(FSOPT_NOFOLLOW | FSOPT_ATTR_CMN_EXTENDED)) == 0
            }
            if ask(ATTR_CMNEXT_PRIVATESIZE | ATTR_CMNEXT_CLONEID | ATTR_CMNEXT_CLONE_REFCNT), b.loadUnaligned(as: UInt32.self) >= 24 {
                return (b.loadUnaligned(fromByteOffset: 4, as: Int64.self), b.loadUnaligned(fromByteOffset: 12, as: UInt64.self), Int(b.loadUnaligned(fromByteOffset: 20, as: UInt32.self)))
            }
            // Starszy system nie zna numerów kopii.
            guard ask(ATTR_CMNEXT_PRIVATESIZE), b.loadUnaligned(as: UInt32.self) >= 12 else { return nil }
            return (b.loadUnaligned(fromByteOffset: 4, as: Int64.self), 0, 1)
        }
    }
}
