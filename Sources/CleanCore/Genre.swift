import Foundation

/// Rodzaj programu, zgadywany po nazwie. Służy tylko do dobrania ikony, nigdy do decyzji o usuwaniu.
public enum Genre: String, CaseIterable, Sendable {
    case game, browser, mail, chat, ai, graphics, video, music, reading, office, cloud, security, machine, developer, tool, parts, empty, unknown

    /// Krótkie słowo musi być osobnym członem nazwy, długie (od 6 liter) może być jej częścią.
    public static func of<S: Sequence>(_ names: S) -> Genre where S.Element == String {
        var parts: Set<String> = [], whole: [String] = []
        for n in names {
            let low = n.lowercased()
            parts.formUnion(low.split { !$0.isLetter && !$0.isNumber }.map(String.init))
            // Każdy człon identyfikatora osobno, żeby słowo nie powstało na ich styku.
            whole += low.split(separator: ".").map { $0.filter { $0.isLetter || $0.isNumber } }
        }
        for (genre, words) in vocabulary where words.contains(where: { w in parts.contains(w) || whole.contains(w) || w.count >= 6 && whole.contains { $0.contains(w) } }) { return genre }
        return .unknown
    }

    private static let vocabulary: [(Genre, [String])] = [
        (.machine, ["bluestacks", "crossover", "winehq", "wine", "whisky", "vmware", "parallels", "virtualbox", "utm", "qemu", "playcover", "windows95", "docker", "noxappplayer", "genymotion", "heroic"]),
        (.game, ["gameloft", "asphalt", "realracing", "driveclub", "steam", "steamlink", "steamemu", "valvesoftware", "valve", "gog", "epicgames", "unrealengine", "unity3d", "roblox", "minecraft", "mojang",
                 "blizzard", "battlenet", "battle", "riotgames", "ubisoft", "rockstargames", "rebellion", "feralinteractive", "aspyr", "coffeestain", "aquiris", "phoboslab", "libremines", "recomp", "larecomp",
                 "zdoom", "gzdoom", "uzdoom", "dhewm3", "yquake2", "vkquake", "quake", "openmohaa", "openjo", "openjk", "maelstrom", "monogame", "scummvm", "dosbox", "retroarch", "openemu", "dolphinemulator", "pcsx2",
                 "aethersx2", "rpcs3", "ryujinx", "ppsspp", "nxnative", "torchlight", "runicgames", "sourceengine", "celeste", "factorio", "terraria", "stardewvalley", "hollowknight", "devilution", "diasurgical",
                 "gameprep", "netflixngp", "ngp", "game", "games", "gaming", "itch", "geforcenow", "moonlight", "pgr4"]),
        (.browser, ["firefox", "mozilla", "chrome", "chromium", "brave", "bravesoftware", "opera", "operasoftware", "vivaldi", "arc", "thebrowser", "edgemac", "zen", "helium", "orion", "duckduckgo", "ddg", "torbrowser", "librewolf", "waterfox"]),
        (.mail, ["mail", "protonmail", "nubomail", "thunderbird", "canarymail", "airmail", "sparkmailapp", "readdlespark", "mimestream", "outlook", "mailspring"]),
        (.chat, ["signal", "whatsapp", "telegram", "discord", "slack", "messenger", "facebook", "viber", "skype", "teams", "zoom", "threema", "whatrust", "beeper", "webex", "teamviewer", "anydesk"]),
        (.ai, ["chatgpt", "openai", "anthropic", "claude", "claudefordesktop", "mindmac", "ollama", "lmstudio", "copilot", "perplexity", "msty", "diffusionbee", "coremlcache"]),
        (.graphics, ["pixelmator", "affinity", "affinityphoto", "affinitydesigner", "seriflabs", "photoshop", "lightroom", "illustrator", "adobe", "luminar", "skylum", "topaz", "topazlabs", "imageoptim", "vectormagic", "sketch",
                     "figma", "gimp", "inkscape", "krita", "blender", "autodesk", "sketchup", "planner5d", "upscayl", "photobulk", "colorsnapper", "colorslurp", "acorn", "captureone", "darktable"]),
        (.video, ["netflix", "youtube", "vlc", "videolan", "iina", "mpv", "plex", "infuse", "kodi", "handbrake", "obsproject", "obs", "davinci", "finalcut", "screenflow", "aiv", "aivapp", "primevideo", "hbomax", "disneyplus", "downie", "permute", "stremio"]),
        (.music, ["spotify", "tidal", "deezer", "soundcloud", "audacity", "ableton", "garageband", "logicpro", "audiohijack", "rogueamoeba", "foobar2000", "swinsian", "vox", "roon", "sonos", "broadcasts"]),
        (.reading, ["reeder", "reederapp", "netnewswire", "ranchero", "apollo", "thorium", "edrlab", "calibre", "kindle", "lassen", "readkit", "feedly", "pocket", "instapaper", "unread"]),
        (.office, ["pdfexpert", "readdle", "notion", "obsidian", "evernote", "craft", "lukiapp", "lukilabs", "wordcraft", "pdfcraft", "microsoft", "office", "libreoffice", "openoffice", "softmaker", "freeoffice", "acrobat", "bear", "ulysses", "todoist", "things3", "notes", "poedit"]),
        (.cloud, ["dropbox", "maestral", "onedrive", "googledrive", "drivefs", "nextcloud", "owncloud", "syncthing", "megasync", "pcloud", "transmit", "cyberduck", "filezilla", "transmission", "qbittorrent", "utorrent", "folx", "jdownloader", "unison"]),
        (.security, ["1password", "onepassword", "agilebits", "bitwarden", "keepassxc", "lastpass", "dashlane", "adguard", "malwarebytes", "littlesnitch", "obdev", "vallum", "murus", "lulu", "nordvpn", "expressvpn", "protonvpn", "mullvad", "tunnelblick", "wireguard", "surfshark", "avast", "kaspersky"]),
        (.developer, ["vscode", "vscodium", "rscode", "cursor", "xcode", "jetbrains", "intellij", "pycharm", "webstorm", "androidstudio", "sublimetext", "sublimehq", "iterm", "iterm2", "warp", "postman", "insomnia", "tableplus", "sourcetree", "gitkraken", "githubdesktop", "githubclient", "npm", "electronbuilder", "raywenderlich", "mono"]),
        (.tool, ["cleanmymac", "macpaw", "pearcleaner", "trashme", "jibapps", "appcleaner", "onyx", "coconutbattery", "battery", "menubarstats", "istatmenus", "bjango", "stats", "monitorcontrol", "buhontfs", "removemacai", "raycast", "alfred",
                 "bettertouchtool", "bettermouse", "rectangle", "magnet", "karabiner", "translucent", "shortcuts", "keka", "unarchiver", "homebrew", "balenaetcher", "bartender", "hazel", "amphetamine", "calendr"]),
    ]
}
