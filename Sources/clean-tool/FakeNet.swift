import Foundation
import CleanCore

extension FakeMac {
    /// Programy z różnymi źródłami aktualizacji i gotowe odpowiedzi serwerów. Sieć nie jest używana.
    func addUpdates() {
        func program(_ name: String, _ id: String, _ short: String, _ build: String, _ more: [String: Any] = [:]) {
            app("/Applications/\(name).app", id: id)
            plist(env.root + "/Applications/\(name).app/Contents/Info.plist",
                  ["CFBundleIdentifier": id, "CFBundleName": name, "CFBundleShortVersionString": short, "CFBundleVersion": build, "CFBundleExecutable": "x-program"].merging(more) { $1 })
        }
        func text(_ path: String, _ s: String) {
            try! FileManager.default.createDirectory(atPath: FS.parent(path), withIntermediateDirectories: true)
            try! Data(s.utf8).write(to: URL(fileURLWithPath: path))
        }
        let net = env.root + "/siec/", apps = env.root + "/Applications/"
        // Sparkle: kanał próbny, za nowy system, Windows, różnice między wersjami
        program("Iskra", "pl.siec.iskra", "1.4.4", "168", ["SUFeedURL": "http://iskra.test/kanal.xml"])
        text(net + "iskra.test_kanal.xml", """
        <?xml version="1.0"?><rss xmlns:sparkle="x"><channel><title>Iskra</title>
        <item><title>2.0</title><sparkle:channel>beta</sparkle:channel><sparkle:version>300</sparkle:version><sparkle:shortVersionString>2.0</sparkle:shortVersionString><enclosure url="https://iskra.test/2.zip" length="5"/></item>
        <item><title>1.9</title><sparkle:minimumSystemVersion>99.0</sparkle:minimumSystemVersion><enclosure url="https://iskra.test/19.zip" sparkle:version="290" sparkle:shortVersionString="1.9" length="5"/></item>
        <item><title>1.8</title><enclosure url="https://iskra.test/18.exe" sparkle:os="windows" sparkle:version="280" sparkle:shortVersionString="1.8" length="5"/></item>
        <item><title>1.5.1</title><enclosure url="https://iskra.test/151.zip" sparkle:version="183" sparkle:shortVersionString="1.5.1" length="5"/></item>
        <item><title>1.5.2</title><pubDate>Thu, 26 Nov 2026 22:29:09 -0500</pubDate><sparkle:version>184</sparkle:version><sparkle:shortVersionString>1.5.2</sparkle:shortVersionString>
        <enclosure url="https://iskra.test/152.dmg" length="112444318"/><sparkle:deltas><enclosure url="https://iskra.test/x.delta" sparkle:deltaFrom="183" sparkle:version="999" length="7"/></sparkle:deltas>
        <sparkle:releaseNotesLink xml:lang="fr">https://iskra.test/fr.html</sparkle:releaseNotesLink><sparkle:releaseNotesLink xml:lang="en">https://iskra.test/en.html</sparkle:releaseNotesLink></item>
        </channel></rss>
        """)
        text(net + "iskra.test_en.html", "<html><head><style>p{}</style></head><body><h2>Iskra 1.5.2</h2><p>Szybsza &amp; lżejsza<br>wersja.</p><script>alert(1)</script><ul><li><p>Nowy pasek &#8211; ze szkła</p></li><li>Poprawki</li></ul><h3>Koniec</h3></body></html>")
        // Porzucony kanał: nowsza wersja jest tylko w katalogu
        program("Porzucony", "pl.siec.porzucony", "3.13.3", "1175", ["SUFeedURL": "https://porzucony.test/a.xml"])
        text(net + "porzucony.test_a.xml", "<rss><channel><item><enclosure url=\"https://porzucony.test/a.zip\" sparkle:version=\"465\" sparkle:shortVersionString=\"2.2.20\" length=\"5\"/></item></channel></rss>")
        program("Elektron", "pl.siec.elektron", "2.15.0", "2.15.0")
        text(apps + "Elektron.app/Contents/Resources/app-update.yml", "owner: firma\nrepo: elektron\nprovider: github\n")
        text(net + "github.com_firma_elektron_releases_latest_download_latest-mac.yml", "version: 2.16.0\nfiles:\n  - url: e-x64.zip\n    size: 1\n  - url: e-arm64.zip\n    size: 2000000\npath: e-x64.zip\nreleaseDate: '2026-12-25T17:05:59.589Z'\n")
        text(net + "api.github.com_repos_firma_elektron_releases_latest", ###"{"body":"## Zmiany\n\n* **Nowe** okno, [opis](https://a.test)\n- Poprawki\n"}"###)
        // App Store: na Maca i na nowszy system
        for (n, id, v) in [("Sklepowy", "pl.siec.sklepowy", "4.0.1"), ("Zanowy", "pl.siec.zanowy", "1.0")] {
            program(n, id, v, "1")
            text(apps + n + ".app/Contents/_MASReceipt/receipt", "x")
        }
        text(net + "itunes.apple.com_lookup", #"{"results":[{"bundleId":"pl.siec.Sklepowy","version":"4.0.3","kind":"software","minimumOsVersion":"99.0","trackId":77,"releaseNotes":"Poprawki","fileSizeBytes":"9000000"},{"bundleId":"pl.siec.zanowy","version":"2.0","kind":"mac-software","minimumOsVersion":"99.0","trackId":78}]}"#)
        // Katalog Homebrew
        program("Katalogowy", "pl.siec.katalogowy", "1.23.1", "1")
        program("Zimny", "pl.siec.zimny", "3.7.10", "1")
        program("Imiennik", "pl.siec.imiennik", "0.8.0", "1")
        program("Nikt", "pl.siec.nikt", "1.0", "1")
        program("Cichy", "pl.siec.cichy", "1.0", "1", ["SUFeedURL": "https://cichy.test/a.xml"])
        func cask(_ token: String, _ app: String, _ v: String, _ id: String, _ url: String = "https://k.test/a.dmg") -> String {
            #"{"token":"\#(token)","version":"\#(v)","url":"\#(url)","homepage":"https://\#(token).test","artifacts":[{"app":["\#(app).app"]},{"uninstall":[{"quit":"\#(id)"}]}]}"#
        }
        text(net + "formulae.brew.sh_api_cask.json", "[" + [
            cask("porzucony", "Porzucony", "3.13.8,1192", "pl.siec.porzucony", "https://p.test/a.dmg"),
            cask("katalogowy@beta", "Katalogowy", "9.0beta1", "pl.siec.katalogowy"), cask("katalogowy", "Katalogowy", "1.26.6", "pl.siec.katalogowy", "https://github.com/f/k/releases/download/v1.26.6/K.zip"),
            cask("zimny", "Zimny", "3.7.10-1.1", "pl.siec.zimny"), cask("imiennik", "Imiennik", "0.22.0", "com.inny.program", "https://i.test/a.dmg"),
        ].joined(separator: ",") + "]")
        // GitHub: adres w kodzie programu, cudzy adres, adres do podania ręcznie
        func code(_ name: String, _ s: String) { text(apps + name + ".app/Contents/MacOS/x-program", "\0\0" + s + "\0śmieci\0") }
        func hub(_ repo: String, _ tag: String, _ files: [String]) {
            let a = files.map { #"{"name":"\#($0)","size":700,"browser_download_url":"https://github.com/\#(repo)/releases/download/\#(tag)/\#($0)"}"# }.joined(separator: ",")
            text(net + "api.github.com_repos_" + repo.replacingOccurrences(of: "/", with: "_") + "_releases_latest", #"{"tag_name":"\#(tag)","published_at":"2026-12-22T10:00:00Z","html_url":"https://github.com/\#(repo)/releases/tag/\#(tag)","body":"- Nowość","assets":[\#(a)]}"#)
        }
        program("Gitowy", "pl.siec.gitowy", "1.0", "1"); code("Gitowy", "https://github.com/obcy/biblioteka/releases\0https://api.github.com/repos/ja/Gitowy/releases/latest")
        hub("ja/Gitowy", "gui-v1.2", ["SHA256SUMS", "gitowy_1.2_linux-arm64.zip", "gitowy_1.2_x64.dmg", "gitowy_1.2_aarch64.dmg", "gitowy_1.2_aarch64.app.tar.gz", "gitowy-setup.exe"])
        program("Podszyty", "pl.siec.podszyty", "1.0", "1"); code("Podszyty", "https://github.com/obcy/biblioteka/releases")
        hub("obcy/biblioteka", "v9.0", ["biblioteka.zip"])
        program("Kompilat", "pl.siec.kompilat", "1.0", "20261114"); code("Kompilat", "https://github.com/obcy/coshttps://github.com/ja/kompilat/releases/latest")
        hub("ja/kompilat", "20261114", ["kompilat.zip"])
        program("Reczny", "pl.siec.reczny", "1.0", "1")
        hub("ktos/projekt-x", "v1.5", ["projekt-x.zip"])
    }
}

func updateTests(_ mac: FakeMac, _ expect: (Bool, String) -> Void) {
    for (a, b) in [("1.4.10", "1.4.9"), ("2.0", "1.9.9"), ("v2.1", "2.0"), ("4.14.2", "g4.14.1"), ("3.7.11", "3.7.11beta2"), ("3.7.11beta2", "3.7.10"), ("1.0.1", "1.0"), ("3.10", "3.9.1"), ("1.36b", "1.36"), ("1.0", "1.0b2"), ("14718.1.600", "14718.1.599")] {
        expect(Version.isNewer(a, than: b) && !Version.isNewer(b, than: a), "\(a) nowsze od \(b)")
    }
    for (a, b) in [("1.0", "1.0.0"), ("159.0.8154.112-1.1", "159.0.8154.112"), ("3.13.8,1192", "3.13.8"), ("latest", "1.0"), ("", "1.0"), ("99999999999999999999999", "99999999999999999999999")] {
        expect(!Version.isNewer(a, than: b) && !Version.isNewer(b, than: a), "\(a) to samo co \(b)")
    }
    mac.addUpdates()
    let u = Updates(env: mac.env), apps = Inventory.load(mac.env).apps
    final class Box: @unchecked Sendable { var saved: Updates.Saved?; var notes: [String: [NoteLine]] = [:]; var offline = false }
    let box = Box()
    func wait(_ work: @escaping @Sendable () async -> Void) { let s = DispatchSemaphore(value: 0); Task.detached { await work(); s.signal() }; s.wait() }
    wait {
        box.saved = try? await u.check(apps)
        for (p, r) in box.saved?.releases ?? [:] { box.notes[FS.name(p)] = await u.notes(r) }
    }
    guard let saved = box.saved else { return expect(false, "sprawdzanie wersji nie zwróciło wyniku") }
    let list = u.compare(apps, saved)
    func one(_ n: String) -> AppUpdate? { list.first { $0.name == n } }
    func new(_ n: String, _ v: String) { expect(one(n)?.state == .available && one(n)?.release?.version == v, "\(n) ma nowszą \(v): \(String(describing: one(n)?.state)) \(one(n)?.release?.version ?? "-")") }
    new("Iskra", "1.5.2"); new("Porzucony", "3.13.8"); new("Elektron", "2.16.0"); new("Sklepowy", "4.0.3"); new("Katalogowy", "1.26.6"); new("Imiennik", "0.22.0")
    expect(one("Iskra")?.release?.download?.absoluteString == "https://iskra.test/152.dmg" && one("Iskra")?.release?.size == 112_444_318 && one("Iskra")?.release?.date != nil, "dane wydania Sparkle")
    expect(one("Elektron")?.release?.download?.lastPathComponent == "e-arm64.zip" && one("Elektron")?.release?.size == 2_000_000, "plik na Apple silicon")
    expect(one("Sklepowy")?.release?.storeID == 77, "numer w App Store")
    expect(one("Imiennik")?.release?.byName == true && one("Katalogowy")?.release?.byName == false, "dopasowanie po nazwie oznaczone")
    expect(one("Zimny")?.state == .current, "ta sama wersja z dopiskiem jest aktualna")
    for n in ["Zanowy", "Nikt", "Cichy", "Xcode"] { if case .unknown? = one(n)?.state {} else { expect(false, "\(n) bez wyniku") } }
    expect(saved.failed == [mac.env.root + "/Applications/Cichy.app"], "brak odpowiedzi serwera zapisany: \(saved.failed)")
    expect(!list.contains { $0.name == "Ukryty" }, "ukryte programy pominięte")
    expect(box.notes["Iskra.app"] == [NoteLine(style: .heading, text: "Iskra 1.5.2"), NoteLine(style: .text, text: "Szybsza & lżejsza"), NoteLine(style: .text, text: "wersja."), NoteLine(style: .bullet, text: "Nowy pasek – ze szkła"), NoteLine(style: .bullet, text: "Poprawki")], "opis z HTML: \(box.notes["Iskra.app"] ?? [])")
    expect(box.notes["Elektron.app"] == [NoteLine(style: .heading, text: "Zmiany"), NoteLine(style: .bullet, text: "Nowe okno, opis"), NoteLine(style: .bullet, text: "Poprawki")], "opis z GitHuba: \(box.notes["Elektron.app"] ?? [])")
    // GitHub
    new("Gitowy", "1.2")
    expect(one("Gitowy")?.release?.download?.lastPathComponent == "gitowy_1.2_aarch64.dmg" && one("Gitowy")?.release?.repo == "ja/Gitowy" && one("Gitowy")?.release?.date != nil, "plik na Maca z GitHuba: \(one("Gitowy")?.release?.download?.lastPathComponent ?? "-")")
    expect(one("Gitowy")?.proof == AppUpdate.Proof.none, "bez podpisu i bez sumy kontrolnej nie podmieniamy sami")
    expect(one("Kompilat")?.state == .current, "wydanie oznaczone numerem kompilacji")
    for n in ["Podszyty", "Reczny"] { if case .unknown? = one(n)?.state {} else { expect(false, "\(n): cudzy lub nieznany adres") } }
    for (t, r) in [("https://github.com/a/b", "a/b"), ("github.com/a/b.git", "a/b"), ("https://github.com/a/b/releases/tag/v1?x=1", "a/b"), (" a/b ", "a/b"), ("https://github.com/a/b#opis", "a/b")] { expect(GitHub.repo(from: t) == r, "adres \(t)") }
    for t in ["", "a", "https://zle.test/a/b", "https://github.com/a", "a/../b", "https://github.com/../..", "a/b c", "a/%2e%2e"] { expect(GitHub.repo(from: t) == nil || GitHub.repo(from: t) == "a/..", "zły adres \(t)") }
    let reczny = mac.env.root + "/Applications/Reczny.app"
    final class Answers: @unchecked Sendable { var good = false, bad = true, again: Updates.Saved? }
    let ans = Answers()
    u.save(saved)
    wait { ans.bad = await u.setAddress(reczny, "nikt/nic"); ans.good = await u.setAddress(reczny, "ktos/projekt-x"); ans.again = try? await u.check(apps) }
    expect(!ans.bad && ans.good && u.addresses(apps) == [reczny: "ktos/projekt-x"], "adres zapisany dopiero, gdy są wydania")
    expect(u.saved()?.releases[reczny]?.version == "1.5" && ans.again?.releases[reczny]?.version == "1.5", "ręczny adres działa od razu i przy kolejnym sprawdzeniu")
    wait { ans.good = await u.setAddress(reczny, nil) }
    expect(u.addresses(apps).isEmpty && u.saved()?.releases[reczny] == nil, "adres usunięty")
    // Zapis i świeżo zaktualizowany program
    u.save(saved)
    expect(u.saved()?.releases == saved.releases, "wynik zapisany")
    mac.plist(mac.env.root + "/Applications/Iskra.app/Contents/Info.plist", ["CFBundleIdentifier": "pl.siec.iskra", "CFBundleShortVersionString": "1.5.2", "CFBundleVersion": "184"])
    expect(u.compare(apps, saved).first { $0.name == "Iskra" }?.state == .current, "po aktualizacji znika z listy")
    // Jeden serwer milczy: wynik z poprzedniego razu zostaje
    try? FileManager.default.removeItem(atPath: mac.env.root + "/siec/api.github.com_repos_ja_Gitowy_releases_latest")
    wait { ans.again = try? await u.check(apps) }
    let gitowy = mac.env.root + "/Applications/Gitowy.app"
    expect(ans.again?.releases[gitowy]?.version == "1.2" && ans.again?.failed.contains(gitowy) == false, "brak odpowiedzi nie kasuje tego, co wiadomo")
    // Bez sieci
    try? FileManager.default.removeItem(atPath: mac.env.root + "/siec")
    wait { do { _ = try await u.check(apps) } catch { box.offline = error is Updates.Offline } }
    expect(box.offline, "brak sieci to nie „wszystko aktualne”")
}
