import Foundation

/// Gdzie szukać. W testach cały „Mac” to jeden folder tymczasowy, więc kod usuwający
/// nie ma jak sięgnąć do prawdziwych plików.
public struct Env: Sendable {
    public let root: String        // "" na prawdziwym dysku
    public let home: String
    public let temp: String        // DARWIN_USER_TEMP_DIR
    public let cache: String       // DARWIN_USER_CACHE_DIR
    public var isTest: Bool { !root.isEmpty }

    public var library: String { home + "/Library" }
    public var trash: String { home + "/.Trash" }
    public var data: String { library + "/Application Support/NuboClean" }
    public func system(_ path: String) -> String { root + path }

    public static let live = Env(
        root: "",
        home: FS.real(NSHomeDirectory()) ?? NSHomeDirectory(),
        temp: darwinDir(_CS_DARWIN_USER_TEMP_DIR),
        cache: darwinDir(_CS_DARWIN_USER_CACHE_DIR))

    /// `root` musi istnieć; nie może to być „/” ani prawdziwy katalog domowy.
    public static func test(root: String) -> Env? {
        guard let r = FS.real(root), r != "/", r.split(separator: "/").count >= 3,
              r != FS.real(NSHomeDirectory()) else { return nil }
        return Env(root: r, home: r + "/Users/test", temp: r + "/private/var/folders/T", cache: r + "/private/var/folders/C")
    }

    private static func darwinDir(_ name: Int32) -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard confstr(name, &buffer, buffer.count) > 0 else { return "/nonexistent" }
        return FS.real(String(cString: buffer)) ?? "/nonexistent"
    }
}
