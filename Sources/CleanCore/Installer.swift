import Foundation
import Security
import CryptoKit

/// Kto podpisał program. Według tego poznajemy, że nowa wersja jest od tego samego twórcy.
struct Signer {
    let id: String, team: String?, leaf: Data
    let requirement: SecRequirement

    /// nil, gdy program nie ma podpisu z certyfikatem: wtedy nie ma jak sprawdzić pochodzenia.
    init?(_ path: String) {
        guard let code = Self.code(path) else { return nil }
        var info: CFDictionary?, need: SecRequirement?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess, let d = info as? [String: Any],
              let id = d[kSecCodeInfoIdentifier as String] as? String,
              let chain = d[kSecCodeInfoCertificates as String] as? [SecCertificate], let first = chain.first,
              SecCodeCopyDesignatedRequirement(code, [], &need) == errSecSuccess, let need else { return nil }
        self.id = id
        team = d[kSecCodeInfoTeamIdentifier as String] as? String
        leaf = SecCertificateCopyData(first) as Data
        requirement = need
    }

    private static func code(_ path: String) -> SecStaticCode? {
        var c: SecStaticCode?
        return SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &c) == errSecSuccess ? c : nil
    }

    /// Nic w programie nie zmieniono ani nie dołożono od podpisania, także gdy podpis jest tylko tymczasowy.
    static func isIntact(_ path: String) -> Bool {
        guard let code = code(path) else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), nil) == errSecSuccess
    }

    /// Podpis jest nienaruszony, a program spełnia ten sam warunek tożsamości, którego macOS używa dla zainstalowanej wersji.
    func accepts(_ path: String) -> Bool {
        guard let other = Signer(path), other.id == id, team == nil ? other.leaf == leaf : other.team == team, let code = Self.code(path) else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode), requirement) == errSecSuccess
    }
}

/// Pobiera nową wersję, sprawdza ją i podmienia program. Stara wersja znika z dysku, gdy nowa jest już na miejscu.
public struct Installer: Sendable {
    public enum Step: Sendable, Equatable { case downloading(Double), checking, installing }
    public enum Outcome: Sendable, Equatable {
        case updated
        /// Aktualizacja to pakiet .pkg. Instaluje go macOS w swoim oknie.
        case package(String)
    }
    public struct Failure: Error, Equatable {
        public let text: String
        /// Plik nie wygląda na wydany przez twórcę programu, więc nie proponujemy go też w przeglądarce.
        public let isSuspicious: Bool
        public init(_ t: String, suspicious: Bool = false) { text = t; isSuspicious = suspicious }
    }
    /// Pobiera plik do podanego miejsca.
    public typealias Download = @Sendable (_ from: URL, _ to: String, _ progress: @escaping @Sendable (Double) -> Void) async throws -> Void

    let env: Env
    let download: Download
    public init(env: Env) { self.env = env; download = env.isTest ? Self.files(env.root + "/siec") : Self.web }

    /// Programu, który należy do administratora, nie da się podmienić bez hasła.
    public static func isReplaceable(_ path: String) -> Bool { access(path, W_OK) == 0 && access(FS.parent(path), W_OK) == 0 }

    static func proof(_ path: String, _ r: Release?) -> AppUpdate.Proof {
        guard let r, r.source != .appStore, let url = r.download else { return .none }
        if Signer(path) != nil { return .signature }
        guard r.source == .github, let repo = r.repo, r.sha256 != nil, GitHub.isOwn(url, repo) else { return .none }
        return .checksum
    }
    /// Czy zainstalowany program ma podpis, z którym da się porównać nową wersję.
    public static func canVerify(_ path: String) -> Bool { Signer(path)?.accepts(path) ?? false }

    /// `quit` zamyka program i mówi, czy się udało. Wywoływane dopiero, gdy nowa wersja jest sprawdzona i gotowa.
    public func install(_ u: AppUpdate, quit: @Sendable () async -> Bool, progress: @escaping @Sendable (Step) -> Void) async throws -> Outcome {
        guard var r = u.release, r.source != .appStore else { throw Failure(L("Nie wiadomo, skąd pobrać nową wersję.")) }
        // Od sprawdzenia mogła minąć doba, a niektóre projekty wydają co kilka godzin i kasują poprzednie pliki.
        if r.source == .github, let repo = r.repo, let d = try? await Updates(env: env).fetch(GitHub.latest(repo), 3_000_000), let new = GitHub.release(d, repo: repo), new.download != nil { r = new }
        guard let url = r.download else { throw Failure(L("Nie wiadomo, skąd pobrać nową wersję.")) }
        let target = u.path
        guard target.hasSuffix(".app"), let before = FS.info(target), before.isDirectory, FS.real(target) == target else { throw Failure(L("Programu nie ma już w tym miejscu.")) }
        let signer = Signer(target)
        guard Self.proof(target, r) != .none else { throw Failure(L("Zainstalowana wersja nie ma podpisu twórcy, więc nie da się sprawdzić, czy nowa jest od niego. Pobierz ją ręcznie.")) }
        // Bez stałego podpisu program mógł być przerabiany na miejscu, a stara wersja znika na zawsze.
        guard signer != nil || Signer.isIntact(target) else { throw Failure(L("W tym programie są zmienione lub dołożone pliki, które zniknęłyby przy podmianie. Zainstaluj nową wersję ręcznie.")) }
        let old = Updates.Local(target)

        // Folder na tym samym dysku, żeby podmiana była jednym, niepodzielnym ruchem.
        guard let place = try? FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: URL(fileURLWithPath: target), create: true) else { throw Failure(L("Nie udało się utworzyć folderu roboczego.")) }
        let work = FS.real(place.path) ?? place.path
        var keep = false
        defer { if !keep { try? FileManager.default.removeItem(atPath: work) } }

        progress(.downloading(0))
        let file = work + "/pobrane"
        do { try await download(url, file) { progress(.downloading($0)) } }
        catch is CancellationError { throw CancellationError() }
        catch let f as Failure { throw f }
        catch { if Task.isCancelled { throw CancellationError() }; throw Failure(L("Nie udało się pobrać nowej wersji.")) }
        try Task.checkCancellation()

        progress(.checking)
        if let sum = r.sha256, Self.sha256(file) != sum { throw Failure(L("Pobrany plik ma inną sumę kontrolną, niż podaje GitHub. Nic nie zostało zmienione."), suspicious: true) }
        let fresh = work + "/nowa", out = work + "/rozpakowane"
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: fresh, withIntermediateDirectories: true)
        // Nie w folderze roboczym: w „TemporaryItems” macOS nie pozwala czytać podłączonych obrazów.
        let mount = (FS.real(NSTemporaryDirectory()) ?? NSTemporaryDirectory()) + "/NuboClean-" + UUID().uuidString
        defer { rmdir(mount) }
        try Self.unpack(file, out, mount: mount)
        if let app = Self.find(in: out, id: old.id) {
            try FileManager.default.moveItem(atPath: app, toPath: fresh + "/" + FS.name(target))
        } else if let p = Self.package(in: out) {
            let result = try package(p, signer, work)
            keep = true
            return result
        }
        let new = fresh + "/" + FS.name(target)
        guard FS.info(new)?.isDirectory == true else { throw Failure(L("W pobranym pliku nie ma tego programu.")) }

        // Ten sam twórca, nienaruszony podpis, ta sama zgoda Apple i wersja naprawdę nowsza.
        let isRight: (String) -> Bool = { signer?.accepts($0) ?? Signer.isIntact($0) }
        guard isRight(new) else { throw Failure(L("Nowa wersja ma inny lub uszkodzony podpis niż zainstalowana. Nic nie zostało zmienione."), suspicious: true) }
        if Self.isTrusted(target), !Self.isTrusted(new) { throw Failure(L("macOS nie ufa pobranej wersji. Nic nie zostało zmienione."), suspicious: true) }
        if signer == nil {
            let was = Self.bytes(target), will = Self.bytes(new)
            guard was < will * 3 || was - will < 200_000_000 else { throw Failure(L("Zainstalowany program jest dużo większy od nowej wersji i może mieć w środku Twoje pliki. Nic nie zostało zmienione.")) }
        }
        let now = Updates.Local(new)
        guard Version.isNewer(now.short, than: old.short) || (!Version.isNewer(old.short, than: now.short) && Version.isNewer(now.build, than: old.build)) else { throw Failure(L("Pobrany plik nie zawiera nowszej wersji.")) }
        let d = NSDictionary(contentsOfFile: new + "/Contents/Info.plist"), v = ProcessInfo.processInfo.operatingSystemVersion
        if let need = d?["LSMinimumSystemVersion"] as? String, Version.isNewer(need, than: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)") { throw Failure(L("Nowa wersja wymaga macOS \(need).")) }
        guard Self.isReplaceable(target) else { throw Failure(L("Ten program należy do administratora. Zaktualizuj go w nim samym.")) }
        try Task.checkCancellation()

        progress(.installing)
        guard await quit() else { throw Failure(L("Program nie dał się zamknąć. Zamknij go i spróbuj ponownie.")) }
        // Od pobrania mogło minąć kilka minut: program musi być ciągle ten sam.
        guard let still = FS.info(target), still.device == before.device, still.inode == before.inode else { throw Failure(L("Program zmienił się w trakcie aktualizacji. Sprawdź wersje ponownie.")) }
        guard renamex_np(new, target, UInt32(RENAME_SWAP)) == 0 else {
            throw Failure(errno == EPERM || errno == EACCES ? L("macOS nie pozwolił podmienić programu. Włącz NuboClean w Ustawieniach: Prywatność i ochrona, Zarządzanie aplikacjami.") : L("Nie udało się podmienić programu."))
        }
        // Po zamianie pod `new` leży stara wersja. Kasujemy ją dopiero, gdy nowa na swoim miejscu jest w porządku.
        guard isRight(target) else {
            _ = renamex_np(new, target, UInt32(RENAME_SWAP))
            throw Failure(L("Nowa wersja nie przeszła ostatniego sprawdzenia. Stara wróciła na miejsce."))
        }
        return .updated   // folder roboczy ze starą wersją znika w `defer`
    }

    /// Pakiet musi być podpisany przez tę samą firmę, co program.
    private func package(_ path: String, _ signer: Signer?, _ work: String) throws -> Outcome {
        guard let team = signer?.team, !team.isEmpty else { throw Failure(L("Nie da się sprawdzić, kto przygotował instalator.")) }
        let copy = work + "/" + FS.name(path)
        if path != copy { try FileManager.default.copyItem(atPath: path, toPath: copy) }
        var text = ""
        guard Self.tool("/usr/sbin/pkgutil", ["--check-signature", copy], output: &text) == 0, let first = text.split(separator: "\n").first(where: { $0.contains("1. ") }),
              first.contains("Developer ID Installer:"), first.trimmingCharacters(in: .whitespaces).hasSuffix("(\(team))"),
              Self.tool("/usr/sbin/spctl", ["-a", "-t", "install", copy]) == 0 else { throw Failure(L("Instalator nie jest podpisany przez twórcę programu. Nic nie zostało zmienione."), suspicious: true) }
        return .package(copy)
    }

    // MARK: Narzędzia

    private static func sha256(_ path: String) -> String? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        var sum = SHA256()
        while true {
            guard let part = autoreleasepool(invoking: { try? h.read(upToCount: 4 << 20) ?? Data() }) else { return nil }
            if part.isEmpty { break }
            sum.update(data: part)
        }
        return sum.finalize().map { String(format: "%02x", $0) }.joined()
    }
    /// Suma długości plików, bez zaglądania w dowiązania.
    private static func bytes(_ app: String) -> Int64 {
        var n: Int64 = 0
        let e = FileManager.default.enumerator(at: URL(fileURLWithPath: app), includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        while let u = e?.nextObject() as? URL { if let v = try? u.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true { n += Int64(v.fileSize ?? 0) } }
        return n
    }

    private static func unpack(_ file: String, _ out: String, mount: String) throws {
        if isImage(file) {
            try FileManager.default.createDirectory(atPath: mount, withIntermediateDirectories: true)
            // Bez odpowiedzi na wejściu: obraz z umową do zaakceptowania się nie otworzy i użytkownik zrobi to sam.
            guard tool("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount, file]) == 0 else { throw Failure(L("Nie udało się otworzyć pobranego obrazu dysku.")) }
            let copied = tool("/usr/bin/ditto", [mount, out]) == 0
            if tool("/usr/bin/hdiutil", ["detach", mount]) != 0 { _ = tool("/usr/bin/hdiutil", ["detach", "-force", mount]) }
            guard copied else { throw Failure(L("Nie udało się skopiować nowej wersji.")) }
            return
        }
        switch head(file, 4) {
        case Array("xar!".utf8): try FileManager.default.moveItem(atPath: file, toPath: out + "/instalator.pkg")
        case [0x50, 0x4B, 0x03, 0x04]: guard tool("/usr/bin/ditto", ["-x", "-k", file, out]) == 0 else { throw Failure(L("Nie udało się rozpakować pobranego pliku.")) }
        default: guard tool("/usr/bin/tar", ["-xf", file, "-C", out]) == 0 else { throw Failure(L("Nie udało się rozpakować pobranego pliku.")) }
        }
    }

    /// Szuka płytko i nie wchodzi w dowiązania, np. do /Applications na obrazie dysku.
    private static func search(_ folder: String, _ depth: Int, _ hit: (String) -> Bool) -> String? {
        let paths = FS.list(folder).filter { !$0.hasPrefix("._") && $0 != "__MACOSX" }.map { folder + "/" + $0 }
        if let p = paths.first(where: hit) { return p }
        guard depth > 1 else { return nil }
        for p in paths where !p.hasSuffix(".app") && !p.hasSuffix(".pkg") && FS.info(p)?.isDirectory == true { if let f = search(p, depth - 1, hit) { return f } }
        return nil
    }
    static func find(in folder: String, id: String) -> String? {
        search(folder, 3) { $0.hasSuffix(".app") && FS.info($0)?.isDirectory == true && !id.isEmpty && Updates.Local($0).id == id }
    }
    static func package(in folder: String) -> String? { search(folder, 2) { $0.hasSuffix(".pkg") && FS.info($0)?.isFile == true } }

    private static func head(_ path: String, _ n: Int) -> [UInt8] {
        guard let h = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? h.close() }
        return Array((try? h.read(upToCount: n)) ?? Data())
    }
    /// Obraz dysku ma na końcu 512-bajtowy opis, który zaczyna się od „koly”.
    private static func isImage(_ path: String) -> Bool {
        guard let h = FileHandle(forReadingAtPath: path), let end = try? h.seekToEnd(), end > 512 else { return false }
        defer { try? h.close() }
        try? h.seek(toOffset: end - 512)
        return Array((try? h.read(upToCount: 4)) ?? Data()) == Array("koly".utf8)
    }
    private static func isTrusted(_ app: String) -> Bool { tool("/usr/sbin/spctl", ["-a", "-t", "exec", app]) == 0 }

    private static func tool(_ path: String, _ arguments: [String]) -> Int32 { var s = ""; return tool(path, arguments, output: &s) }
    private static func tool(_ path: String, _ arguments: [String], output: inout String) -> Int32 {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        output = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return p.terminationStatus
    }

    // MARK: Pobieranie

    private final class Watch: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var task: URLSessionTask?
        func urlSession(_ s: URLSession, didCreateTask t: URLSessionTask) { lock.withLock { task = t } }
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest n: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) {
            guard let u = n.url.flatMap({ Updates.secure($0.absoluteString) }) else { return done(nil) }
            var q = n
            q.url = u
            done(q)
        }
        var state: (got: Int64, all: Int64) { lock.withLock { (task?.countOfBytesReceived ?? 0, task?.countOfBytesExpectedToReceive ?? 0) } }
        func stop() { lock.withLock { task?.cancel() } }
    }

    static let web: Download = { url, to, progress in
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 3 * 3600
        c.httpShouldSetCookies = false
        c.httpAdditionalHeaders = ["User-Agent": "AppUpdateCheck/1.0"]
        let session = URLSession(configuration: c), watch = Watch()
        defer { session.finishTasksAndInvalidate() }
        let full = LockedFlag()
        let meter = Task {
            while !Task.isCancelled {
                let s = watch.state
                if s.all > 0 {
                    progress(min(Double(s.got) / Double(s.all), 1))
                    // Archiwum, rozpakowany program i stara wersja muszą zmieścić się naraz.
                    let free = (try? URL(fileURLWithPath: FS.parent(to)).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
                    if free < (s.all - s.got) + s.all * 3 { full.set(); watch.stop(); return }
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        defer { meter.cancel() }
        do {
            let (file, r) = try await session.download(from: url, delegate: watch)
            guard (r as? HTTPURLResponse)?.statusCode == 200 else { try? FileManager.default.removeItem(at: file); throw URLError(.badServerResponse) }
            try FileManager.default.moveItem(at: file, to: URL(fileURLWithPath: to))
        } catch { if full.value { throw Failure(L("Za mało wolnego miejsca na dysku.")) }; throw error }
        progress(1)
    }
    private final class LockedFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var on = false
        func set() { lock.withLock { on = true } }
        var value: Bool { lock.withLock { on } }
    }

    /// Na próbę: plik z folderu zamiast z sieci.
    static func files(_ folder: String) -> Download {
        { url, to, progress in
            let name = ((url.host ?? "") + url.path).replacingOccurrences(of: "/", with: "_")
            for i in 0..<4 { progress(Double(i) / 4); try await Task.sleep(for: .milliseconds(60)) }
            try FileManager.default.copyItem(atPath: folder + "/" + name, toPath: to)
        }
    }
}
