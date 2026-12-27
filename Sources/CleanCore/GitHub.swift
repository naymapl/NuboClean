import Foundation

/// Wydania programów na GitHubie. Adres bierzemy z samego programu albo od użytkownika.
public enum GitHub {
    /// „https://github.com/autor/projekt/releases”, „github.com/autor/projekt.git” albo „autor/projekt”.
    public static func repo(from text: String) -> String? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = t.range(of: "github.com/", options: .caseInsensitive) { t = String(t[r.upperBound...]) } else if t.contains("://") { return nil }
        if t.hasPrefix("repos/") { t = String(t.dropFirst(6)) }
        let bits = t.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard bits.count >= 2 else { return nil }
        let owner = bits[0]
        var name = String(bits[1].prefix { $0 != "?" && $0 != "#" })
        if name.hasSuffix(".git") { name = String(name.dropLast(4)) }
        return Updates.isPlain(owner) && Updates.isPlain(name) ? owner + "/" + name : nil
    }

    private static func letters(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }

    /// Adres wydań wpisany w kod programu. Liczy się tylko taki, którego nazwa zgadza się z nazwą programu,
    /// bo w środku bywają też adresy cudzych projektów i bibliotek.
    static func embedded(in app: String) -> String? {
        let d = NSDictionary(contentsOfFile: app + "/Contents/Info.plist"), exe = d?["CFBundleExecutable"] as? String ?? ""
        guard !exe.isEmpty, !exe.contains("/") else { return nil }
        let name = letters((FS.name(app) as NSString).deletingPathExtension)
        guard name.count >= 3 else { return nil }
        for file in [app + "/Contents/MacOS/" + exe, app + "/Contents/Info.plist"] {
            guard let i = FS.info(file), i.isFile, i.bytes < 400_000_000, let data = try? Data(contentsOf: URL(fileURLWithPath: file), options: .alwaysMapped) else { continue }
            for r in addresses(data) {
                let bits = r.split(separator: "/").map { letters(String($0)) }
                if bits[1] == name || bits[0] + bits[1] == name { return r }
            }
        }
        return nil
    }

    private static func addresses(_ data: Data) -> [String] {
        var found: [String] = []
        let mark = Array("github.com/".utf8)
        data.withUnsafeBytes { (all: UnsafeRawBufferPointer) in
            guard let base = all.baseAddress else { return }
            var at = 0
            while at < all.count, let hit = memmem(base + at, all.count - at, mark, mark.count) {
                let start = base.distance(to: hit) + mark.count
                var end = start
                while end < all.count, end - start < 200, all[end] > 32, all[end] < 127, !"\"'<>`\\".utf8.contains(all[end]) { end += 1 }
                let text = String(decoding: all[start..<end], as: UTF8.self)
                if text.range(of: "^(repos/)?[A-Za-z0-9._-]+/[A-Za-z0-9._-]+/releases", options: .regularExpression) != nil, let r = repo(from: "github.com/" + text), !found.contains(r) { found.append(r) }
                at = start   // adresy bywają sklejone jeden za drugim
            }
        }
        return found
    }

    /// Plik leży w wydaniach dokładnie tego projektu.
    static func isOwn(_ url: URL, _ repo: String) -> Bool {
        url.scheme == "https" && url.host?.lowercased() == "github.com" && !url.path.contains("/../") && url.path.lowercased().hasPrefix("/\(repo.lowercased())/releases/download/")
    }

    static func latest(_ repo: String) -> URL { URL(string: "https://api.github.com/repos/\(repo)/releases/latest")! }

    static func release(_ data: Data, repo: String) -> Release? {
        guard let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let tag = d["tag_name"] as? String, Version.isReadable(tag) else { return nil }
        // „gui-v1.0.2”, „app2-1.4”: numer zaczyna się tam, gdzie są cyfry z kropką, a gdy ich nie ma, od pierwszej cyfry.
        let from = tag.range(of: "[0-9]+\\.[0-9]", options: .regularExpression)?.lowerBound ?? tag.firstIndex { $0.isASCII && $0.isNumber } ?? tag.startIndex
        var r = Release(version: String(tag[from...]), source: .github)
        r.repo = repo
        r.date = (d["published_at"] as? String).flatMap(Updates.day)
        r.page = (d["html_url"] as? String).flatMap(Updates.secure)
        r.notes = d["body"] as? String
        let own = letters(String(repo.split(separator: "/")[1]))
        var best = 0
        for a in d["assets"] as? [[String: Any]] ?? [] {
            guard let n = a["name"] as? String, let u = (a["browser_download_url"] as? String).flatMap(Updates.secure) else { continue }
            let s = score(n.lowercased(), own)
            if s > best {
                best = s; r.download = u; r.size = (a["size"] as? NSNumber)?.int64Value
                r.sha256 = (a["digest"] as? String).flatMap { $0.hasPrefix("sha256:") && $0.count == 71 ? String($0.dropFirst(7)).lowercased() : nil }
            }
        }
        return r
    }

    /// 0: to nie jest program na Maca z tym procesorem.
    private static func score(_ n: String, _ own: String) -> Int {
        let kinds = [".dmg": 4, ".zip": 3, ".tar.xz": 2, ".tar.gz": 2, ".tbz": 2, ".tar.bz2": 2, ".pkg": 1]
        guard let kind = kinds.first(where: { n.hasSuffix($0.key) }) else { return 0 }
        func has(_ l: [String]) -> Bool { l.contains(where: n.contains) }
        if has(["linux", "win32", "win64", "windows", "android", "ubuntu", "freebsd", "-ios", "_ios", "dsym", "symbols", "debug", "source", "-src", "_src"]) { return 0 }
        let isMac = kind.key == ".dmg" || kind.key == ".pkg" || has(["mac", "darwin", "osx", ".app."])
        // Zwykły .zip bez słowa o systemie bierzemy tylko wtedy, gdy nazywa się jak projekt.
        guard isMac || letters(n).hasPrefix(own) else { return 0 }
        #if arch(arm64)
        let mine = ["arm64", "aarch64", "apple-silicon", "applesilicon"], other = ["x86_64", "x86-64", "x64", "amd64", "intel"]
        #else
        let mine = ["x86_64", "x86-64", "x64", "amd64", "intel"], other = ["arm64", "aarch64", "apple-silicon", "applesilicon"]
        #endif
        let fits = has(mine) || n.contains("universal")
        if has(other), !fits { return 0 }
        return kind.value + (fits ? 20 : 0) + (isMac ? 10 : 0)
    }
}
