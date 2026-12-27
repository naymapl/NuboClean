import Foundation

/// Wydania samego NuboClean.
public enum Own {
    /// Pełny adres w kodzie programu sprawia też, że NuboClean widać z wersją na liście aktualizacji (`GitHub.embedded`).
    public static let page = URL(string: "https://github.com/naymapl/NuboClean/releases")!
    static let repo = GitHub.repo(from: page.absoluteString)!

    /// Opis zmian w jednym języku, bez instrukcji instalacji i sumy kontrolnej.
    /// W opisie wydania najpierw jest część polska, potem angielska od nagłówka „Changes”.
    public static func notes(_ r: Release, english: Bool = isEnglish) -> [NoteLine] {
        let all = Notes.read(r.notes ?? "")
        func at(_ words: [String]) -> Int? { all.firstIndex { l in words.contains { l.text.lowercased().hasPrefix($0) } } }
        let end = at(["instalacja", "installation", "sha-256"]) ?? all.count
        guard let other = at(["changes", "what it does", "what's new"]), other < end else { return Array(all[..<end]) }
        return Array(english ? all[(other + 1)..<end] : all[..<other])
    }
}

extension Updates {
    /// Pyta GitHuba tylko o NuboClean. Rzuca błąd, gdy nie ma odpowiedzi albo jest niezrozumiała.
    public func own(_ path: String) async throws -> AppUpdate {
        guard let r = GitHub.release(try await fetch(GitHub.latest(Own.repo), 3_000_000), repo: Own.repo) else { throw Offline() }
        // Lista aktualizacji ma pokazywać to samo, ale jej data sprawdzenia się nie zmienia.
        if var s = saved() { s.releases[path] = r; s.failed.remove(path); save(s) }
        let l = Local(path), isNew = Self.isNewer(r, than: l) && r.download != nil
        return AppUpdate(path: path, name: "NuboClean", version: l.short, state: isNew ? .available : .current, release: r, proof: isNew ? Installer.proof(path, r) : .none)
    }
}
