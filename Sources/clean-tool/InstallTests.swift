import Foundation
import CleanCore
import CryptoKit

@discardableResult func shell(_ tool: String, _ a: String..., at: String? = nil) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool); p.arguments = a
    p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
    if let at { p.currentDirectoryURL = URL(fileURLWithPath: at) }
    do { try p.run() } catch { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0
}

extension FakeMac {
    static let identity = "NuboClean Local Signing"

    /// Prawdziwy, podpisany program z jednym plikiem w zasobach.
    @discardableResult func signed(_ path: String, _ id: String, _ version: String, sign: String? = identity, as other: String? = nil, _ more: [String: Any] = [:]) -> Bool {
        let c = path + "/Contents"
        plist(c + "/Info.plist", ["CFBundleIdentifier": id, "CFBundleName": (FS.name(path) as NSString).deletingPathExtension, "CFBundlePackageType": "APPL", "CFBundleExecutable": "x",
                                  "CFBundleShortVersionString": version, "CFBundleVersion": version].merging(more) { $1 })
        try! FileManager.default.createDirectory(atPath: c + "/MacOS", withIntermediateDirectories: true)
        try! FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: c + "/MacOS/x")
        file(c + "/Resources/dane.bin", 50_000)
        guard let sign else { return shell("/usr/bin/codesign", "--remove-signature", c + "/MacOS/x") }
        return shell("/usr/bin/codesign", "--force", "--sign", sign, "--identifier", other ?? id, path)
    }

    /// Zainstalowany program 1.0 z kanałem, który prowadzi do pliku `ext` z wersją `offered`.
    func installable(_ name: String, _ ext: String, offered: String = "2.0", make: (_ folder: String, _ archive: String) -> Void) {
        let host = name.lowercased() + ".test", net = env.root + "/siec/"
        signed(env.root + "/Applications/\(name).app", "pl.inst." + name.lowercased(), "1.0", sign: name == "Bezpodpisu" ? nil : Self.identity, ["SUFeedURL": "https://\(host)/k.xml"])
        try! FileManager.default.createDirectory(atPath: net, withIntermediateDirectories: true)
        try! Data("<rss><channel><item><enclosure url=\"https://\(host)/plik.\(ext)\" sparkle:version=\"\(offered)\" sparkle:shortVersionString=\"\(offered)\" length=\"900000\"/></item></channel></rss>".utf8).write(to: URL(fileURLWithPath: net + host + "_k.xml"))
        let folder = env.root + "/praca/" + name
        try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        make(folder, net + host + "_plik." + ext)
        try? FileManager.default.removeItem(atPath: folder)
    }
    /// Program 1.0 z podpisem tymczasowym, którego wydanie 2.0 jest na GitHubie.
    func onHub(_ name: String, id: String? = nil, sign: String = "-", sum: String? = nil, noSum: Bool = false, host: String? = nil) {
        let repo = "ja/" + name.lowercased(), net = env.root + "/siec/", folder = env.root + "/praca/" + name, own = "pl.hub." + name.lowercased()
        signed(env.root + "/Applications/\(name).app", own, "1.0", sign: "-", ["Zrodlo": "https://github.com/\(repo)/releases"])
        try! FileManager.default.createDirectory(atPath: net, withIntermediateDirectories: true)
        signed(folder + "/\(name).app", id ?? own, "2.0", sign: sign)
        let url = host ?? "https://github.com/\(repo)/releases/download/v2.0/\(name).zip"
        let file = net + url.dropFirst(8).replacingOccurrences(of: "/", with: "_")
        zip(folder, file)
        try? FileManager.default.removeItem(atPath: folder)
        let hash = sum ?? SHA256.hash(data: FileManager.default.contents(atPath: file)!).map { String(format: "%02x", $0) }.joined()
        let json = #"{"tag_name":"v2.0","body":"- Nowość","assets":[{"name":"\#(name).zip","size":900000,\#(noSum ? "" : #""digest":"sha256:\#(hash)","#)"browser_download_url":"\#(url)"}]}"#
        try! Data(json.utf8).write(to: URL(fileURLWithPath: net + "api.github.com_repos_ja_\(name.lowercased())_releases_latest"))
    }
    func zip(_ folder: String, _ to: String) { shell("/usr/bin/ditto", "-c", "-k", folder, to) }

    func addInstalls() {
        installable("Zipek", "zip") { signed($0 + "/Zipek.app", "pl.inst.zipek", "2.0"); zip($0, $1) }
        installable("Obrazek", "dmg") {
            // Inna nazwa niż zainstalowana i skrót do Programów, jak na prawdziwych obrazach.
            signed($0 + "/OBRAZEK 2.app", "pl.inst.obrazek", "2.0")
            try! FileManager.default.createSymbolicLink(atPath: $0 + "/Applications", withDestinationPath: "/Applications")
            shell("/usr/bin/hdiutil", "create", "-srcfolder", $0, "-volname", "Obrazek", "-format", "UDZO", "-ov", $1)
        }
        installable("Tarek", "tar.xz") { signed($0 + "/Tarek.app", "pl.inst.tarek", "2.0"); shell("/usr/bin/tar", "-cJf", $1, "Tarek.app", at: $0) }
        installable("Falszywy", "zip") { signed($0 + "/Falszywy.app", "pl.inst.falszywy", "2.0", sign: "-"); zip($0, $1) }
        onHub("Hubik"); onHub("Zlasuma", sum: String(repeating: "a", count: 64))
    }
}

func installTests(_ mac: FakeMac, _ expect: (Bool, String) -> Void) {
    guard mac.signed(mac.env.root + "/praca/proba.app", "pl.inst.proba", "1.0") else { print("Pominięto testy podmiany: brak certyfikatu „\(FakeMac.identity)”"); return }
    mac.addInstalls()
    mac.installable("Zepsuty", "zip") { signed($0 + "/Zepsuty.app", $0, $1) }
    func signed(_ app: String, _ folder: String, _ to: String) {
        mac.signed(app, "pl.inst.zepsuty", "2.0")
        mac.file(app + "/Contents/Resources/dane.bin", 50_000)   // zmienione po podpisaniu
        mac.zip(folder, to)
    }
    mac.installable("Przebrany", "zip") { mac.signed($0 + "/Przebrany.app", "pl.inst.przebrany", "2.0", as: "pl.kto.inny"); mac.zip($0, $1) }
    mac.installable("Obcy", "zip") { mac.signed($0 + "/Obcy.app", "pl.inst.cos.innego", "2.0"); mac.zip($0, $1) }
    mac.installable("Tasama", "zip") { mac.signed($0 + "/Tasama.app", "pl.inst.tasama", "1.0"); mac.zip($0, $1) }
    mac.installable("Zanowymac", "zip") { mac.signed($0 + "/Zanowymac.app", "pl.inst.zanowymac", "2.0", ["LSMinimumSystemVersion": "99.0"]); mac.zip($0, $1) }
    mac.installable("Bezpodpisu", "zip") { mac.signed($0 + "/Bezpodpisu.app", "pl.inst.bezpodpisu", "2.0"); mac.zip($0, $1) }
    mac.installable("Uparty", "zip") { mac.signed($0 + "/Uparty.app", "pl.inst.uparty", "2.0"); mac.zip($0, $1) }
    mac.installable("Przerwany", "zip") { mac.signed($0 + "/Przerwany.app", "pl.inst.przerwany", "2.0"); mac.zip($0, $1) }
    mac.installable("Smiec", "zip") { mac.file($1, 9_000); _ = $0 }
    mac.installable("Pakiet", "pkg") {
        mac.signed($0 + "/r/Inny.app", "pl.inst.wpakiecie", "2.0")
        shell("/usr/bin/pkgbuild", "--root", $0 + "/r", "--identifier", "pl.inst.pakiet", "--version", "2", $1)
    }

    mac.onHub("Awans", sign: FakeMac.identity)   // pierwsza wersja ze stałym podpisem
    mac.onHub("Bezsumy", noSum: true)
    mac.onHub("Cudzyplik", host: "https://github.com/obcy/cudzyplik/releases/download/v2.0/Cudzyplik.zip")
    mac.onHub("Inneid", id: "pl.hub.kto.inny")
    mac.onHub("Dolozony"); mac.file(mac.env.root + "/Applications/Dolozony.app/Contents/Resources/moje.sav", 3_000)
    mac.onHub("Olbrzym")
    let big = mac.env.root + "/Applications/Olbrzym.app"   // pliki dołożone przed podpisaniem, jak gra w PGR4
    mac.file(big + "/Contents/Resources/gra.bin", 10); truncate(big + "/Contents/Resources/gra.bin", 260_000_000)
    shell("/usr/bin/codesign", "--force", "--sign", "-", big)

    let env = mac.env, installer = Installer(env: env), updates = Updates(env: env)
    final class Box: @unchecked Sendable { let lock = NSLock(); var list: [AppUpdate] = [], result: [String: String] = [:], quits: [String] = [], steps: Set<String> = [] }
    let box = Box(), done = DispatchSemaphore(value: 0), bin = Set(FS.list(env.trash))
    Task.detached {
        let apps = Inventory.load(env).apps
        if let s = try? await updates.check(apps) { box.list = updates.compare(apps, s).filter { FS.exists($0.path + "/Contents/MacOS/x") } }
        await withTaskGroup(of: Void.self) { group in
            // Po trzy naraz: sprawdzanie podpisu blokuje wątek i przy dwudziestu wszystkie czekałyby na siebie.
            for (i, u) in box.list.enumerated() {
                if i >= 3 { await group.next() }
                group.addTask {
                    let work = Task { () -> String in
                        do {
                            let r = try await installer.install(u, quit: { box.lock.withLock { box.quits.append(u.name) }; return u.name != "Uparty" }, progress: { s in box.lock.withLock { _ = box.steps.insert("\(s)".prefix(6).description) } })
                            return "\(r)"
                        } catch is CancellationError { return "przerwane" } catch { return (error as? Installer.Failure)?.text ?? "\(error)" }
                    }
                    if u.name == "Przerwany" { try? await Task.sleep(for: .milliseconds(80)); work.cancel() }
                    let text = await work.value
                    box.lock.withLock { box.result[u.name] = text }
                }
            }
        }
        done.signal()
    }
    done.wait()
    func version(_ n: String) -> String { (NSDictionary(contentsOfFile: env.root + "/Applications/\(n).app/Contents/Info.plist")?["CFBundleShortVersionString"] as? String) ?? "brak" }
    for n in ["Zipek", "Obrazek", "Tarek", "Hubik", "Awans"] {
        expect(box.result[n] == "updated" && version(n) == "2.0" && box.quits.contains(n), "\(n) zaktualizowany: \(box.result[n] ?? "-") \(version(n))")
        expect(shell("/usr/bin/codesign", "--verify", "--strict", env.root + "/Applications/\(n).app"), "\(n): podpis po podmianie cały")
    }
    for (n, why) in [("Falszywy", "podpis"), ("Zepsuty", "podpis"), ("Przebrany", "podpis"), ("Obcy", "nie ma tego programu"), ("Tasama", "nowszej"), ("Zanowymac", "wymaga macOS"), ("Bezpodpisu", "nie ma podpisu"),
                     ("Uparty", "zamknąć"), ("Przerwany", "przerwane"), ("Smiec", "rozpakować"), ("Zlasuma", "sumę kontrolną"), ("Bezsumy", "nie ma podpisu"), ("Cudzyplik", "nie ma podpisu"), ("Inneid", "nie ma tego programu"), ("Dolozony", "dołożone"), ("Olbrzym", "dużo większy"), ("Pakiet", "kto przygotował instalator")] {
        expect(box.result[n]?.contains(why) == true && version(n) == "1.0", "\(n) nietknięty (\(why)): \(box.result[n] ?? "-") \(version(n))")
        if n != "Uparty" { expect(!box.quits.contains(n), "\(n): programu nie zamykano na darmo") }
    }
    expect(Set(FS.list(env.trash)) == bin, "stare wersje nie trafiają do Kosza")
    expect(!FS.list(env.root + "/Applications").contains { !$0.hasSuffix(".app") }, "nic nie zostało obok programów")
    expect(box.steps.count == 3, "kroki postępu: \(box.steps)")
}
