import Foundation

/// Praca na plikach, do których trzeba hasła administratora. O hasło pyta macOS w swoim oknie,
/// raz na całą operację. NuboClean go nie widzi i nigdzie nie zapisuje.
public struct Admin: Sendable {
    public enum Result: Sendable, Equatable { case finished, cancelled, failed(String) }
    public struct Move: Sendable {
        let path: String, id: String, target: String?   // bez celu: usuń
        public init(path: String, id: String, target: String?) { self.path = path; self.id = id; self.target = target }
    }

    public let run: @Sendable (_ prompt: String, _ arguments: [String]) -> Result
    public init(run: @escaping @Sendable (_ prompt: String, _ arguments: [String]) -> Result) { self.run = run }

    /// Stały tekst. Ścieżki dostaje jako argumenty, więc żadna nazwa pliku nie stanie się poleceniem.
    /// Wchodzi do folderu i działa już tylko na nazwie w nim: podmiana folderu na dowiązanie nic nie da.
    /// Plik musi mieć ten sam numer, co przy skanowaniu.
    static let script = """
    PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH; unset CDPATH
    uid=$1; must=$2; shift 2
    while [ $# -ge 3 ]; do
      src=$1; id=$2; dst=$3; shift 3
      dir=${src%/*}; name=${src##*/}; ok=0
      if cd -P "$dir" 2>/dev/null && [ "$(pwd -P)" = "$dir" ] && [ ! -L "./$name" ] && [ "$(stat -f %d:%i "./$name" 2>/dev/null)" = "$id" ]; then
        case "$dir" in
          /Library/LaunchDaemons) launchctl bootout system "$dir/$name" >/dev/null 2>&1 ;;
          /Library/LaunchAgents) launchctl bootout "gui/$uid" "$dir/$name" >/dev/null 2>&1 ;;
        esac
        if [ -z "$dst" ]; then
          # Najpierw próba zmiany nazwy: gdy macOS odmawia, nic nie znika w połowie.
          try="./.NuboClean-$$"
          if [ ! -e "$try" ] && [ ! -L "$try" ] && mv "./$name" "$try" 2>/dev/null && mv "$try" "./$name" 2>/dev/null; then rm -rfx "./$name" 2>/dev/null; fi
        elif [ "$(cd -P "${dst%/*}" 2>/dev/null && pwd -P)" = "${dst%/*}" ] && [ ! -e "$dst" ] && [ ! -L "$dst" ]; then mv "./$name" "$dst" 2>/dev/null
        fi
        if [ ! -e "./$name" ] && [ ! -L "./$name" ]; then ok=1; fi
      fi
      if [ "$must" = 1 ] && [ $ok = 0 ]; then exit 0; fi
      must=0
    done
    exit 0
    """

    /// `mustFirst`: gdy nie uda się pierwszego (programu), reszty nie ruszaj.
    public func perform(_ moves: [Move], prompt: String, mustFirst: Bool) -> Result {
        run(prompt, ["\(getuid())", mustFirst ? "1" : "0"] + moves.flatMap { [$0.path, $0.id, $0.target ?? ""] })
    }

    /// Okno macOS z hasłem.
    public static let system = Admin { prompt, arguments in
        launch("/usr/bin/osascript", ["-e", "on run argv", "-e", "set cmd to \"/bin/sh -c \" & quoted form of (item 1 of argv) & \" NuboClean\"",
                                      "-e", "repeat with i from 3 to count of argv", "-e", "set cmd to cmd & \" \" & quoted form of (item i of argv)", "-e", "end repeat",
                                      "-e", "do shell script cmd with prompt (item 2 of argv) with administrator privileges", "-e", "end run", script, prompt] + arguments)
    }

    /// Ten sam skrypt bez uprawnień i bez pytania, do prób na sztucznych plikach.
    public static let unprivileged = Admin { _, arguments in launch("/bin/sh", ["-c", script, "NuboClean"] + arguments) }

    private static func launch(_ tool: String, _ arguments: [String]) -> Result {
        let p = Process(), err = Pipe()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardError = err
        p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { return .failed(error.localizedDescription) }
        let message = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        if p.terminationStatus == 0 { return .finished }
        // -128: „Anuluj”, -60005 i -60006: złe hasło albo zamknięte okno.
        if ["-128", "-60005", "-60006"].contains(where: message.contains) { return .cancelled }
        return .failed(message.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}
