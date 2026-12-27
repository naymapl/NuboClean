import Foundation
import CleanCore

extension FakeMac {
    var prefix: String { env.root + "/opt/homebrew" }
    private func write(_ path: String, _ s: String) {
        try! FileManager.default.createDirectory(atPath: FS.parent(path), withIntermediateDirectories: true)
        try! Data(s.utf8).write(to: URL(fileURLWithPath: path))
    }

    /// Sztuczny Homebrew: skrypt, który udaje odpowiedzi i zmienia tylko swój folder w sztucznym Macu.
    func addBrew() {
        let p = prefix
        for (n, v) in [("lekki", "1.11.1"), ("ciezki", "3.0"), ("przypiety", "1.0"), ("blokada", "1.0"), ("wolny", "1.0"), ("aktualny", "5.0")] { write("\(p)/Cellar/\(n)/\(v)/bin/\(n)", "x") }
        for (n, v) in [("narzedzia", "37.0"), ("zhaslem", "1.0"), ("kaskowy", "1.0"), ("iskra", "1.4.4"), ("wyrzucony", "1.0")] { write("\(p)/Caskroom/\(n)/\(v)/x", "x") }
        // Program usunięty ręcznie: Homebrew wciąż ma wpis i skrót donikąd
        try! FileManager.default.createSymbolicLink(atPath: "\(p)/Caskroom/wyrzucony/1.0/Wyrzucony.app", withDestinationPath: env.root + "/Applications/Wyrzucony.app")
        // Program z Homebrew bez stałego podpisu
        signed(env.root + "/Applications/Kaskowy.app", "pl.siec.kaskowy", "1.0", sign: "-")
        func f(_ n: String, _ old: String, _ new: String, pinned: Bool = false) -> String { #"{"name":"\#(n)","installed_versions":["\#(old)"],"current_version":"\#(new)","pinned":\#(pinned),"pinned_version":null}"# }
        write("\(p)/dane/outdated", #"{"formulae":["# + [f("ciezki", "3.0", "3.1_1"), f("lekki", "1.11.1", "1.12.0"), f("przypiety", "1.0", "2.0", pinned: true), f("blokada", "1.0", "2.0"), f("wolny", "1.0", "2.0"), f("-zla", "1.0", "2.0"), f("a/../b", "1.0", "2.0")].joined(separator: ",")
              + #"],"casks":["# + [f("narzedzia", "37.0", "37.1"), f("zhaslem", "1.0", "2.0"), f("kaskowy", "1.0", "2.0"), f("iskra", "1.4.4", "1.5.2"), f("wyrzucony", "1.0", "2.0")].joined(separator: ",") + "]}")
        func i(_ n: String, _ requested: Bool, _ deps: [String] = []) -> String {
            #"{"name":"\#(n)","desc":"Opis \#(n)","homepage":"https://\#(n).test","installed":[{"version":"1","installed_on_request":\#(requested),"runtime_dependencies":[\#(deps.map { #"{"full_name":"\#($0)"}"# }.joined(separator: ","))]}]}"#
        }
        func c(_ n: String, _ app: String?) -> String { #"{"token":"\#(n)","desc":"Opis \#(n)","homepage":"http://\#(n).test","artifacts":[\#(app.map { #"{"app":["\#($0)"]},"# } ?? ""){"zap":[]}]}"# }
        write("\(p)/dane/info", #"{"formulae":["# + [i("lekki", false), i("ciezki", true, ["lekki"]), i("przypiety", true), i("blokada", true), i("wolny", true), i("aktualny", true, ["lekki", "x/y/ciezki"])].joined(separator: ",")
              + #"],"casks":["# + [c("narzedzia", nil), c("zhaslem", nil), c("kaskowy", "Kaskowy.app"), c("iskra", "Iskra.app"), c("wyrzucony", "Wyrzucony.app")].joined(separator: ",") + "]}")
        // Katalog dla programów: Kaskowy ma nowszą wersję także tam
        let list = env.root + "/siec/formulae.brew.sh_api_cask.json"
        if let old = FileManager.default.contents(atPath: list).map({ String(decoding: $0, as: UTF8.self) }) {
            write(list, old.dropLast() + #",{"token":"kaskowy","version":"2.0","url":"https://kaskowy.test/a.zip","homepage":"https://kaskowy.test","artifacts":[{"app":["Kaskowy.app"]},{"zap":[{"trash":"~/Library/Preferences/pl.siec.kaskowy.plist"}]}]}]"#)
        }
        write("\(p)/bin/brew", ##"""
        #!/bin/bash
        P=$(cd "$(dirname "$0")/.." && pwd -P)
        echo "$* | ask=$HOMEBREW_NO_ASK sudo=$HOMEBREW_NO_SUDO auto=$HOMEBREW_NO_AUTO_UPDATE remove=$HOMEBREW_NO_AUTOREMOVE" >> "$P/dane/wywolania"
        name=${!#}
        case "$1 $2" in
          "update --quiet") [ -e "$P/dane/bez-sieci" ] && { echo "Error: Could not resolve host: test" >&2; exit 1; }; exit 0 ;;
          "outdated --json=v2") cat "$P/dane/outdated"; exit ;;
          "info --json=v2") cat "$P/dane/info"; exit ;;
          "fetch --cask") sleep 0.3; exit 0 ;;
        esac
        [ "$1" = upgrade ] || exit 64
        echo "==> Upgrading 1 requested outdated package:"
        echo "==> Fetching downloads for: $name"
        case "$name" in
          blokada) echo "Error: A \`brew upgrade\` process has already locked $P/Cellar/blokada." >&2; exit 1 ;;
          zhaslem) echo "Error: Failure while executing; \`/usr/bin/sudo -E -- rm\` exited with 1." >&2; exit 1 ;;
          wolny) trap 'touch "$P/dane/przerwany"; exit 130' INT; for i in $(seq 80); do sleep 0.1; done ;;
        esac
        sleep ${BREW_SLEEP:-0.3}
        put() { mkdir -p "$1/$3" && echo x > "$1/$3/x" && rm -rf "$1/$2"; }
        echo "==> Upgrading $name"
        case "$name" in
          lekki) echo "==> Pouring lekki.bottle.tar.gz"; put "$P/Cellar/lekki" 1.11.1 1.12.0 ;;
          ciezki) echo "==> Pouring ciezki.bottle.tar.gz"; put "$P/Cellar/ciezki" 3.0 3.1_1; put "$P/Cellar/lekki" 1.11.1 1.12.0 ;;
          narzedzia) put "$P/Caskroom/narzedzia" 37.0 37.1 ;;
          kaskowy) put "$P/Caskroom/kaskowy" 1.0 2.0; /usr/bin/plutil -replace CFBundleShortVersionString -string 2.0 "$P/../../Applications/Kaskowy.app/Contents/Info.plist"; /usr/bin/plutil -replace CFBundleVersion -string 2.0 "$P/../../Applications/Kaskowy.app/Contents/Info.plist" ;;
        esac
        sleep ${BREW_SLEEP:-0.2}
        """##)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: "\(p)/bin/brew")
    }
}

func brewTests(_ mac: FakeMac, _ expect: (Bool, String) -> Void) {
    expect(Homebrew(env: mac.env) == nil, "bez Homebrew nie ma sekcji")
    mac.addBrew()
    guard let b = Homebrew(env: mac.env) else { return expect(false, "nie znalazł Homebrew") }
    final class Box: @unchecked Sendable { var saved: Homebrew.Saved?, error = "", steps: [Homebrew.Step] = [], quits = 0; let lock = NSLock() }
    func wait(_ work: @escaping @Sendable () async -> Void) { let s = DispatchSemaphore(value: 0); Task.detached { await work(); s.signal() }; s.wait() }
    func check() -> Box { let x = Box(); wait { do { x.saved = try await b.check() } catch { x.error = (error as? Installer.Failure)?.text ?? "\(error)" } }; return x }
    let first = check()
    guard let saved = first.saved else { return expect(false, "Homebrew: \(first.error)") }
    func one(_ n: String) -> BrewPackage? { saved.packages.first { $0.name == n } }
    expect(saved.count == 11 && saved.packages.map(\.name) == ["blokada", "ciezki", "iskra", "kaskowy", "narzedzia", "przypiety", "wolny", "wyrzucony", "zhaslem", "lekki"], "lista pakietów: \(saved.count) \(saved.packages.map(\.name))")
    expect(one("lekki")?.isRequested == false && one("lekki")?.neededBy == ["aktualny", "ciezki"] && one("ciezki")?.neededBy == ["aktualny"], "kto potrzebuje pakietu")
    expect(one("lekki")?.about == "Opis lekki" && one("narzedzia")?.page?.absoluteString == "https://narzedzia.test", "opis i strona")
    expect(one("kaskowy")?.apps == ["Kaskowy.app"] && one("kaskowy")?.command == "brew upgrade --cask kaskowy", "program z oknem")
    expect(one("przypiety")?.isPinned == true, "przypięty")

    func upgrade(_ n: String, quit: Bool = true, cancel: Double? = nil) -> Box {
        let x = Box(), p = one(n)!
        wait {
            let t = Task {
                do { try await b.upgrade(p, quit: { x.lock.withLock { x.quits += 1 }; return quit }, progress: { s in x.lock.withLock { x.steps.append(s) } }) }
                catch { x.error = error is CancellationError ? "anulowano" : (error as? Installer.Failure)?.text ?? "\(error)" }
            }
            if let cancel { try? await Task.sleep(for: .seconds(cancel)); t.cancel() }
            await t.value
        }
        return x
    }
    expect(b.saved()?.packages.contains { $0.name == "wyrzucony" } == false && b.saved()?.packages.contains { $0.name == "kaskowy" } == true, "wyrzucony program nie jest proponowany")
    expect(!upgrade("wyrzucony").error.isEmpty, "wyrzuconego programu nie instalujemy z powrotem")
    let heavy = upgrade("ciezki")
    expect(heavy.error.isEmpty && heavy.steps.first == .downloading && heavy.steps.last == .installing && heavy.quits == 0, "pakiet zaktualizowany: \(heavy.error) \(heavy.steps)")
    let left = b.saved()?.packages.map(\.name) ?? []
    expect(!left.contains("ciezki") && !left.contains("lekki") && left.contains("narzedzia"), "znika z listy razem z tym, co zaktualizowało się przy okazji: \(left)")
    expect(upgrade("lekki").error.isEmpty, "już aktualny to nie błąd")
    let calls = (try? String(contentsOfFile: mac.prefix + "/dane/wywolania", encoding: .utf8)) ?? ""
    expect(!calls.contains("lekki |"), "aktualnego nie rusza")
    expect(calls.split(whereSeparator: \.isNewline).allSatisfy { $0.hasSuffix("ask=1 sudo=1 auto=1 remove=1") }, "bez pytań, hasła i usuwania pakietów: \(calls)")
    let refused = upgrade("kaskowy", quit: false)
    expect(refused.error.contains("zamknąć") && FS.exists(mac.prefix + "/Caskroom/kaskowy/1.0"), "program nie dał się zamknąć: bez zmian")
    let app = upgrade("kaskowy")
    expect(app.error.isEmpty && app.quits == 1, "program z oknem zaktualizowany: \(app.error)")
    expect(upgrade("blokada").error.contains("zajęty"), "drugi Homebrew w Terminalu")
    expect(upgrade("zhaslem").error.contains("hasła"), "pakiet wymagający hasła")
    expect(!upgrade("przypiety").error.isEmpty && FS.exists(mac.prefix + "/Cellar/przypiety/1.0"), "przypiętego nie rusza")
    let t = Date(), stopped = upgrade("wolny", cancel: 0.6)
    expect(stopped.error == "anulowano" && Date().timeIntervalSince(t) < 4 && FS.exists(mac.prefix + "/dane/przerwany") && FS.exists(mac.prefix + "/Cellar/wolny/1.0"), "anulowanie: \(stopped.error) \(Date().timeIntervalSince(t)) s")
    try? FileManager.default.removeItem(atPath: mac.prefix + "/Caskroom/narzedzia")
    expect(b.saved()?.packages.contains { $0.name == "narzedzia" } == false, "odinstalowany znika z listy")
    FileManager.default.createFile(atPath: mac.prefix + "/dane/bez-sieci", contents: nil)
    let off = check()
    expect(off.saved == nil && off.error.contains("nowych wersji") && b.saved() != nil, "bez sieci: błąd, a poprzednia lista zostaje: \(off.error)")
    try? Data("<html>".utf8).write(to: URL(fileURLWithPath: mac.prefix + "/dane/outdated"))
    expect(check().saved == nil, "niezrozumiała odpowiedź to błąd")
}
