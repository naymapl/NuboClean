import Foundation
import Security

public struct AppInfo: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public let path: String
    public let name: String
    public let bundleID: String?
    public let version: String
    public let isApple: Bool
    /// Leży w folderze danych, więc nie widać go w Aplikacjach.
    public let isHidden: Bool
    let names: Set<String>            // znormalizowane nazwy, do dopasowań niepewnych
    let nested: Set<String>           // identyfikatory rozszerzeń i pomocników w środku
    public var lastUsed: Date?
    /// Kiedy program trafił do tego folderu.
    public var added: Date?

    public static func == (a: AppInfo, b: AppInfo) -> Bool { a.path == b.path }
    public func hash(into h: inout Hasher) { h.combine(path) }

    var lowerID: String? { bundleID?.lowercased() }
}

/// Podpis czytamy tylko dla odinstalowywanego programu, bo to wolniejsze.
struct Signature: Sendable {
    var team: String?
    var groups: Set<String> = []

    static func read(_ path: String) -> Signature {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let d = info as? [String: Any] else { return Signature() }
        let rights = d[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        return Signature(team: d[kSecCodeInfoTeamIdentifier as String] as? String,
                         groups: Set((rights?["com.apple.security.application-groups"] as? [String] ?? []).map { $0.lowercased() }))
    }
}

/// Spis programów na tym Macu.
public struct Inventory: Sendable {
    public let apps: [AppInfo]
    /// Identyfikator → ścieżki programów, które się nim posługują.
    let byID: [String: Set<String>]
    let vendors: [String: String]     // „com.firma” → nazwa zainstalowanego programu
    let names: [String: Set<String>]  // nazwa → ścieżki

    public static func load(_ env: Env) -> Inventory {
        var paths: [String] = []
        for folder in [env.system("/Applications"), env.home + "/Applications"] { paths += bundles(in: folder, depth: 4) }
        var hidden = bundles(in: env.library + "/Application Support", depth: 7)
        // Spotlight zna też programy w nietypowych miejscach. Nie pokazujemy ich do
        // odinstalowania, ale dzięki nim ich danych nie bierzemy za resztki.
        var elsewhere: [String] = []
        if !env.isTest {
            elsewhere = spotlight().filter { p in !paths.contains(p) && !hidden.contains(p) && !p.hasPrefix("/System/") && !p.contains("/.Trash/") }
            elsewhere += bundles(in: "/System/Applications", depth: 2)
        }

        // Pomocnicy Steama, Battle.net czy Claude to część widocznego programu, a nie osobne programy.
        let visible = Set(paths.map { Names.plain((FS.name($0) as NSString).deletingPathExtension) })
        let support = env.library + "/Application Support/"
        let inner = hidden.filter { p in
            let top = p.dropFirst(support.count).split(separator: "/").first.map { Names.plain(String($0)) } ?? ""
            return visible.contains(top) || p.contains(".framework/") || p.lowercased().contains(".appbundle/")
        }
        hidden.removeAll { inner.contains($0) }
        elsewhere += inner

        let main = (paths + hidden).compactMap { read($0, hidden: hidden.contains($0)) }
        let others = elsewhere.compactMap { read($0, hidden: false) }
        var byID: [String: Set<String>] = [:], vendors: [String: String] = [:], names: [String: Set<String>] = [:]
        for a in main + others {
            for i in a.nested.union(a.lowerID.map { [$0] } ?? []) { byID[i, default: []].insert(a.path) }
            if let i = a.lowerID, vendors[Names.vendor(i)] == nil { vendors[Names.vendor(i)] = a.name }
            for n in a.names { names[n, default: []].insert(a.path) }
        }
        return Inventory(apps: main.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }, byID: byID, vendors: vendors, names: names)
    }

    /// Najdłuższy pasujący identyfikator: „com.firma.program.pomocnik” → „com.firma.program”.
    func owners(of id: String) -> (id: String, apps: Set<String>)? {
        var parts = id.lowercased().split(separator: ".")
        while parts.count >= 2 {
            let candidate = parts.joined(separator: ".")
            if let apps = byID[candidate] { return (candidate, apps) }
            parts.removeLast()
        }
        return nil
    }

    /// To samo, gdy szukamy plików jednego programu: identyfikator pomocnika, który program trzyma
    /// w folderze danych, nie zasłania samego programu.
    func owners(of id: String, preferring path: String, helpersIn support: String) -> (id: String, apps: Set<String>)? {
        var parts = id.lowercased().split(separator: ".")
        let listed = Set(apps.map(\.path))
        while parts.count >= 2 {
            let candidate = parts.joined(separator: ".")
            if let apps = byID[candidate], apps.contains(path) || !apps.allSatisfy({ FS.isInside($0, support) && !listed.contains($0) }) { return (candidate, apps) }
            parts.removeLast()
        }
        return nil
    }

    private static func bundles(in folder: String, depth: Int) -> [String] {
        guard depth > 0 else { return [] }
        var found: [String] = []
        for name in FS.list(folder) {
            let path = folder + "/" + name
            guard let info = FS.info(path), info.isDirectory else { continue }
            if name.lowercased().hasSuffix(".app") {
                if FS.exists(path + "/Contents/Info.plist") || FS.isDirectory(path + "/Wrapper") { found.append(path) }
            } else if !name.hasPrefix("."), !Guardian.isApple(name), !Guardian.systemNames.contains(name.lowercased()) {
                // Do Kontaktów, kopii iPhone'a itp. nie zaglądamy: macOS pytałby o zgodę.
                found += bundles(in: path, depth: depth - 1)
            }
        }
        return found
    }

    private static func spotlight() -> [String] {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        p.arguments = ["kMDItemContentType == 'com.apple.application-bundle'"]
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    private static func read(_ path: String, hidden: Bool) -> AppInfo? {
        // Aplikacje z iPhone'a trzymają program w środku, w folderze Wrapper.
        var contents = path + "/Contents"
        if FS.isDirectory(path + "/Wrapper"), let inner = FS.list(path + "/Wrapper").first(where: { $0.hasSuffix(".app") }) {
            contents = path + "/Wrapper/" + inner
        }
        guard let d = NSDictionary(contentsOfFile: contents + "/Info.plist") as? [String: Any] else { return nil }
        let file = (FS.name(path) as NSString).deletingPathExtension
        let id = d["CFBundleIdentifier"] as? String
        var names: Set<String> = []
        for n in [file, d["CFBundleName"] as? String, d["CFBundleDisplayName"] as? String, d["CFBundleExecutable"] as? String] {
            guard let n else { continue }
            let bare = n.replacingOccurrences(of: #"\s+v?\d+(\.\d+)*$"#, with: "", options: .regularExpression)
            for v in [Names.plain(n), Names.plain(bare)] where v.count >= 3 && !Names.generic.contains(v) { names.insert(v) }
        }
        var nested: Set<String> = []
        for sub in ["PlugIns", "XPCServices", "Library/LoginItems", "Library/SystemExtensions", "Library/LaunchServices", "Helpers",
                    "Frameworks", "MacOS", "Extensions", "Resources"] {
            nested.formUnion(nestedIDs(contents + "/" + sub, depth: 2))
        }
        for tool in (d["SMPrivilegedExecutables"] as? [String: Any] ?? [:]).keys { nested.insert(tool.lowercased()) }
        nested = nested.filter { !Names.genericIDs.contains($0) && !$0.hasPrefix("com.apple.") }
        let apple = id?.lowercased().hasPrefix("com.apple.") ?? false
        let spotlight = MDItemCreate(nil, path as CFString)
        let used = spotlight.flatMap { MDItemCopyAttribute($0, kMDItemLastUsedDate) as? Date }
        let added = spotlight.flatMap { MDItemCopyAttribute($0, "kMDItemDateAdded" as CFString) as? Date }
        return AppInfo(path: path, name: file, bundleID: id, version: d["CFBundleShortVersionString"] as? String ?? "",
                       isApple: apple, isHidden: hidden, names: names, nested: nested, lastUsed: used, added: added)
    }

    private static func nestedIDs(_ folder: String, depth: Int) -> Set<String> {
        var found: Set<String> = []
        for name in FS.list(folder).prefix(400) {
            let path = folder + "/" + name, ext = (name as NSString).pathExtension.lowercased()
            if ["app", "appex", "xpc", "systemextension"].contains(ext) {
                if let d = NSDictionary(contentsOfFile: path + "/Contents/Info.plist"), let i = d["CFBundleIdentifier"] as? String { found.insert(i.lowercased()) }
                found.formUnion(nestedIDs(path + "/Contents/PlugIns", depth: depth - 1))
            } else if ext == "framework", depth > 0 {
                for v in ["/Versions/Current/XPCServices", "/Versions/Current/Helpers", "/Helpers"] { found.formUnion(nestedIDs(path + v, depth: 0)) }
            } else if folder.hasSuffix("LaunchServices"), Names.isIdentifier(name) {
                found.insert(name.lowercased())
            }
        }
        return found
    }
}
