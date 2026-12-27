import Foundation
import CleanCore

/// Sztuczny „Mac” w nowym folderze: programy, ich dane, resztki i pułapki.
struct FakeMac {
    let env: Env
    let outside: String   // folder poza „Makiem”; nic w nim nie może zniknąć

    init(at base: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: base + "/mac", withIntermediateDirectories: true)
        env = Env.test(root: base + "/mac")!
        outside = FS.real(base)! + "/poza"
        let h = env.home, l = env.library

        app("/Applications/Testowy Edytor.app", id: "pl.test.edytor", extra: ["PlugIns/Podglad.appex": "pl.test.edytor.podglad"])
        app("/Applications/Drugi.app", id: "pl.test.drugi")
        app("/Applications/Signal.app", id: "org.whispersystems.signal-desktop")
        app(String(l.dropFirst(env.root.count)) + "/Application Support/Ukryta Firma/webdeploy/abc/Ukryty.app", id: "com.ukryta.program")

        // Program Apple instalowany osobno i gra z plikami obok zapisów
        app("/Applications/Xcode.app", id: "com.apple.dt.Xcode")
        app("/Applications/PGR4.app", id: "org.zenrecomp.pgr4")
        file(l + "/Application Support/pgr4/game/dane.bin", 300_000)
        file(l + "/Application Support/pgr4/logs/a.log", 5_000)
        plist(l + "/Application Support/CrashReporter/pgr4_0524137C-8D14-5F22-A75B-910370A82955.plist", ["a": 1])
        for n in ["Preferences/com.apple.dt.Xcode.plist", "Preferences/com.apple.dt.xcodebuild.plist"] { plist(l + "/" + n, ["a": 1]) }
        file(l + "/Containers/com.apple.dt.Instruments.InstrumentsShareExtension/Data/x", 5_000)
        file(l + "/Containers/com.apple.Notes/Data/x", 5_000)
        file(env.cache + "/com.apple.dt.CommandLineTools.installondemand/x", 5_000)
        file(env.cache + "/com.apple.WebKit.GPU+pl.test.edytor/x", 5_000)
        file(env.cache + "/com.apple.WebKit.GPU+pl.cudzy.program/x", 5_000)
        file(l + "/Developer/Xcode/UserData/x", 5_000)
        file(l + "/Developer/DVTDownloads/x", 5_000)
        file(l + "/Developer/Inne/x", 5_000)
        file(env.system("/private/var/db/receipts/pl.test.edytor.bom"), 5_000)
        file(env.system("/private/var/db/receipts/pl.test.drugi.bom"), 5_000)
        file(l + "/HTTPStorages/pl.test.edytor-updater/x", 5_000)
        file(l + "/HTTPStorages/pl.test.edytor-pro/x", 5_000)
        file(l + "/Containers/pl.test.edytor.dokladnie36znakow.abc/Data/x", 5_000)

        // Testowy Edytor
        file(l + "/Application Support/pl.test.edytor/dane.db", 40_000)
        file(l + "/Application Support/Testowy Edytor/projekty.db", 30_000)
        file(l + "/Caches/pl.test.edytor/a.bin", 200_000)
        plist(l + "/Preferences/pl.test.edytor.plist", ["a": 1])
        plist(l + "/Preferences/ByHost/pl.test.edytor.01234567-89AB-CDEF-0123-456789ABCDEF.plist", ["a": 1])
        file(l + "/Containers/pl.test.edytor.podglad/Data/x", 5_000)
        file(l + "/Saved Application State/pl.test.edytor.savedState/w.data", 5_000)
        plist(l + "/LaunchAgents/pl.test.start.plist", ["Label": "pl.test.start", "ProgramArguments": [env.root + "/Applications/Testowy Edytor.app/Contents/MacOS/x"]])
        file(l + "/Logs/DiagnosticReports/Testowy Edytor-2026-01-02-101010.ips", 5_000)
        plist(l + "/Preferences/pl.test.drugi.plist", ["b": 1])
        plist(l + "/Preferences/pl.test.edytorek.plist", ["b": 1]) // podobny, ale cudzy
        // Chronione
        file(l + "/Application Support/Signal/sql/db.sqlite", 50_000)
        file(l + "/Application Support/Signal/Code Cache/x", 50_000)
        file(l + "/Application Support/Signal/GPUCache/x", 50_000)
        file(l + "/Application Support/pgr4/user/zapis.sav", 9_000)
        file(l + "/Keychains/login.keychain-db", 9_000)
        file(h + "/Documents/umowa.pdf", 9_000)
        file(h + "/Documents/projekt/node_modules/a.js", 2_000_000)
        file(h + "/Documents/projekt/package.json", 10)
        // Resztki
        file(l + "/Application Support/com.dawny.program/baza", 80_000)
        plist(l + "/Preferences/com.dawny.program.plist", ["a": 1])
        file(l + "/Application Support/Nieznany Folder/x", 70_000)
        // Jeden program rozrzucony po kilku miejscach i pod kilkoma nazwami
        file(l + "/Application Support/Gwiezdna Gra/zapis", 1_500_000)
        file(l + "/Caches/com.gwiezdnagra.GraPlayer/x", 60_000)
        plist(l + "/Preferences/com.gwiezdnagra.GraPlayerKanal.plist", ["a": 1])
        file(l + "/Caches/com.studio.WielkaPrzygoda/x", 40_000)
        file(l + "/Caches/com.studio.WielkaPrzygoda.helper/x", 40_000)
        file(l + "/Caches/com.studio.Inna/x", 40_000)
        file(l + "/Application Support/Crashpad/x", 10)
        for n in ["com.pusta.jeden", "com.pusta2.dwa"] { try fm.createDirectory(atPath: l + "/Application Scripts/" + n, withIntermediateDirectories: true) }
        file(l + "/Caches/com.github.Electron.helper/x", 10_000)
        file(env.system("/Users/Shared/Library/Application Support/BlueStacks/dysk.img"), 300_000)
        plist(l + "/LaunchAgents/com.dawny.agent.plist", ["Label": "x", "Program": "/nie/ma/takiego"])
        file(l + "/Preferences/com.apple.finder.plist", 5_000)
        file(h + "/.staryemulator/dysk", 90_000)
        file(h + "/.ssh/id_ed25519", 90_000)
        file(h + "/Filmy/film.mov", 2_000_000)
        // Zbędne
        file(h + "/Downloads/Instalator.dmg", 500_000)
        file(h + "/Downloads/zdjecie.jpg", 9_000)
        file(h + "/Projekty/web/package.json", 10)
        file(h + "/Projekty/web/node_modules/lib/index.js", 2_000_000)
        file(h + "/Projekty/inne/target/x", 2_000_000) // bez Cargo.toml: nie wolno
        file(env.temp + "/com.stary.temp/x", 20_000)
        file(env.temp + "/com.nowy.temp/x", 20_000)
        file(l + "/Caches/com.sam.cache/x", 20_000)
        file(l + "/Containers/com.piaskownica/Data/Library/Caches/x", 20_000)
        file(l + "/Containers/com.piaskownica/Data/Documents/wazne", 20_000)
        file(l + "/Application Support/Przegladarka/Local State", 10)
        file(l + "/Application Support/Przegladarka/Default/GPUCache/x", 20_000)
        file(l + "/Application Support/Przegladarka/Default/Cookies", 20_000)
        for n in ["CacheStorage", "Database", "ScriptCache"] { file(l + "/Application Support/Przegladarka/Default/Service Worker/" + n + "/x", 1_200_000) }
        file(l + "/Application Support/Przegladarka/Default/IndexedDB/x", 20_000)
        for n in ["7/CacheStorage", "7/IndexedDB", "abc/CacheStorage"] { file(l + "/Application Support/Przegladarka/Default/WebStorage/" + n + "/x", 1_200_000) }
        file(l + "/Application Support/Przegladarka/Default/WebStorage/8/CacheStorage/x", 8_000)
        file(l + "/Application Support/Moje/WebStorage/7/CacheStorage/x", 20_000)
        file(l + "/Application Support/Moje/Service Worker/CacheStorage/x", 20_000) // nie Chromium
        file(l + "/Application Support/Signal/Service Worker/CacheStorage/x", 20_000)
        file(l + "/Application Support/Moje/Cache/x", 20_000) // zwykły folder „Cache”, nie Chromium
        file(env.system("/Users/Shared/Relocated Items/x"), 20_000)
        for p in [env.temp + "/com.stary.temp/x", env.temp + "/com.stary.temp"] {
            try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -30 * 86_400)], ofItemAtPath: p)
        }
        // Pułapki: dowiązania na zewnątrz
        file(outside + "/skarb/klejnot", 9_000)
        try fm.createSymbolicLink(atPath: l + "/Caches/com.pulapka", withDestinationPath: outside + "/skarb")
        try fm.createSymbolicLink(atPath: l + "/Caches/com.sam.cache/link", withDestinationPath: outside + "/skarb")
        try fm.createSymbolicLink(atPath: l + "/Logs", withDestinationPath: outside + "/skarb", replacingNothing: true)
    }

    func file(_ path: String, _ bytes: Int) {
        try! FileManager.default.createDirectory(atPath: FS.parent(path), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: path, contents: Data((0..<bytes).map { _ in UInt8.random(in: 0...255) }))
    }
    func plist(_ path: String, _ d: [String: Any]) {
        try! FileManager.default.createDirectory(atPath: FS.parent(path), withIntermediateDirectories: true)
        (d as NSDictionary).write(toFile: path, atomically: true)
    }
    func app(_ path: String, id: String, extra: [String: String] = [:]) {
        let c = env.root + path + "/Contents"
        plist(c + "/Info.plist", ["CFBundleIdentifier": id, "CFBundleName": (FS.name(path) as NSString).deletingPathExtension, "CFBundleShortVersionString": "1.0", "CFBundleExecutable": "x-program"])
        file(c + "/MacOS/x-program", 60_000)
        for (p, i) in extra { plist(c + "/" + p + "/Contents/Info.plist", ["CFBundleIdentifier": i]) }
    }
}

extension FileManager {
    func createSymbolicLink(atPath p: String, withDestinationPath d: String, replacingNothing: Bool) throws {
        if !FS.exists(p) { try createSymbolicLink(atPath: p, withDestinationPath: d) }
    }
}
