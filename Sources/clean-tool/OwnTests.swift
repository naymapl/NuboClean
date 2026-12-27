import AppKit
import CleanCore
import CryptoKit

extension FakeMac {
    /// Wydanie NuboClean na sztucznym GitHubie. Zwraca opis, taki jak w prawdziwych wydaniach.
    func ownRelease(_ version: String, id: String = "pl.nayma.NuboClean", sign: String = identity) {
        let net = env.root + "/siec/", folder = env.root + "/praca/wlasna", url = "https://github.com/naymapl/NuboClean/releases/download/v\(version)/NuboClean.zip"
        try? FileManager.default.removeItem(atPath: folder)
        try! FileManager.default.createDirectory(atPath: net, withIntermediateDirectories: true)
        signed(folder + "/NuboClean.app", id, version, sign: sign)
        let file = net + url.dropFirst(8).replacingOccurrences(of: "/", with: "_")
        try? FileManager.default.removeItem(atPath: file)
        zip(folder, file)
        let hash = SHA256.hash(data: FileManager.default.contents(atPath: file)!).map { String(format: "%02x", $0) }.joined()
        let body = "## Zmiany\\n\\n- Pierwsza nowość\\n- Druga nowość\\n\\n## Changes\\n\\n- First thing\\n\\n## Instalacja\\n\\nPobierz plik.\\n\\n---\\nSHA-256: `\(hash)`"
        let json = #"{"tag_name":"v\#(version)","html_url":"https://github.com/naymapl/NuboClean/releases/tag/v\#(version)","body":"\#(body)","assets":[{"name":"NuboClean.zip","size":900000,"digest":"sha256:\#(hash)","browser_download_url":"\#(url)"}]}"#
        try! Data(json.utf8).write(to: URL(fileURLWithPath: net + "api.github.com_repos_naymapl_NuboClean_releases_latest"))
    }
}

private final class Holder<T>: @unchecked Sendable { var value: T? }

/// NuboClean aktualizuje sam siebie: znajduje wydanie, czyta opis i podmienia program, także z jasną ikoną.
func ownTests(_ mac: FakeMac, _ expect: (Bool, String) -> Void) {
    let env = mac.env, app = env.root + "/Applications/NuboClean.app", updates = Updates(env: env)
    try? FileManager.default.removeItem(atPath: app)
    guard mac.signed(app, "pl.nayma.NuboClean", "0.15.0") else { return }
    func wait<T: Sendable>(_ work: @escaping @Sendable () async -> T) -> T {
        let box = Holder<T>(), done = DispatchSemaphore(value: 0)
        Task.detached { box.value = await work(); done.signal() }
        done.wait()
        return box.value!
    }
    func ask() -> AppUpdate? { wait { try? await updates.own(app) } }
    func install(_ u: AppUpdate) -> String { wait { do { return "\(try await Installer(env: env).install(u, quit: { true }, progress: { _ in }))" } catch { return (error as? Installer.Failure)?.text ?? "\(error)" } } }
    func version() -> String { NSDictionary(contentsOfFile: app + "/Contents/Info.plist")?["CFBundleShortVersionString"] as? String ?? "brak" }

    try? FileManager.default.removeItem(atPath: env.root + "/siec/api.github.com_repos_naymapl_NuboClean_releases_latest")
    expect(ask() == nil, "NuboClean: bez odpowiedzi GitHuba to błąd, a nie „najnowsza wersja”")
    mac.ownRelease("0.15.0")
    expect(ask()?.state == .current, "NuboClean: ta sama wersja jest aktualna")
    mac.ownRelease("0.9.9")
    expect(ask()?.state == .current, "NuboClean: starszego wydania nie proponujemy")

    mac.ownRelease("0.15.1")
    var old = updates.saved() ?? Updates.Saved(date: Date(timeIntervalSince1970: 1_000_000))
    old.date = Date(timeIntervalSince1970: 1_000_000)
    updates.save(old)
    guard let u = ask(), let r = u.release else { expect(false, "NuboClean: nowa wersja znaleziona"); return }
    expect(u.state == .available && r.version == "0.15.1" && u.version == "0.15.0" && u.proof == .signature, "NuboClean: nowa wersja znaleziona")
    expect(updates.saved()?.releases[app]?.version == "0.15.1" && updates.saved()?.date == old.date, "NuboClean: lista zna nową wersję, a data jej sprawdzenia się nie zmienia")
    let pl = Own.notes(r, english: false).map(\.text), en = Own.notes(r, english: true).map(\.text)
    expect(pl.contains("Pierwsza nowość") && pl.contains("Druga nowość") && !pl.contains { $0.contains("First") || $0.contains("Pobierz") || $0.contains("SHA") }, "opis po polsku: \(pl)")
    expect(en == ["First thing"], "opis po angielsku: \(en)")

    // Jasna ikona to plik dołożony do programu. Nie może zablokować następnej aktualizacji.
    let icon = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { NSColor.white.setFill(); $0.fill(); return true }
    expect(NSWorkspace.shared.setIcon(icon, forFile: app) && FS.exists(app + "/Icon\r"), "własna ikona nałożona")
    let done = install(u)
    expect(done == "updated" && version() == "0.15.1", "NuboClean z własną ikoną zaktualizowany: \(done) \(version())")
    expect(shell("/usr/bin/codesign", "--verify", "--strict", app), "NuboClean: podpis po podmianie cały")
    expect(ask()?.state == .current, "NuboClean: po aktualizacji jest aktualny")

    mac.ownRelease("0.15.2", sign: "-")
    let fake = ask().map(install) ?? "-"
    expect(fake.contains("podpis") && version() == "0.15.1", "NuboClean: wydanie bez podpisu autora odrzucone: \(fake)")
}
