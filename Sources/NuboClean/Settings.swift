import SwiftUI
import CleanCore

/// Język programu. To samo ustawienie zmienia macOS w Ustawieniach: Język i region, Aplikacje.
enum Language: String, CaseIterable {
    case system, pl, en
    var title: String { switch self { case .system: L("Taki jak w systemie"); case .pl: "Polski"; case .en: "English" } }

    static var chosen: Language {
        get {
            let own = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }?["AppleLanguages"] as? [String]
            return own?.first.map { $0.hasPrefix("pl") ? .pl : $0.hasPrefix("en") ? .en : .system } ?? .system
        }
        set { if newValue == .system { UserDefaults.standard.removeObject(forKey: "AppleLanguages") } else { UserDefaults.standard.set([newValue.rawValue], forKey: "AppleLanguages") } }
    }
}

/// Ciemna ikona jest w programie. Jasną macOS nakłada na nią tak jak ikonę wklejoną w Finderze, więc podpis się nie zmienia.
@MainActor enum AppIcon {
    private static let key = "jasna-ikona"
    static var isLight: Bool { UserDefaults.standard.bool(forKey: key) }
    static func image(light: Bool) -> NSImage? { Bundle.main.url(forResource: light ? "AppIconLight" : "AppIcon", withExtension: "icns").flatMap(NSImage.init(contentsOf:)) }

    static func choose(light: Bool) {
        UserDefaults.standard.set(light, forKey: key)
        put(light ? image(light: true) : nil)
    }
    /// Aktualizacja podmienia cały program, więc jasną ikonę trzeba wtedy nałożyć od nowa.
    static func restore() {
        guard isLight, let i = image(light: true) else { return }
        if FS.exists(Bundle.main.bundlePath + "/Icon\r") { NSApp.applicationIconImage = i } else { put(i) }
    }
    private static func put(_ i: NSImage?) {
        let app = Bundle.main.bundlePath
        if app.hasSuffix(".app"), Installer.isReplaceable(app) { NSWorkspace.shared.setIcon(i, forFile: app) }
        NSApp.applicationIconImage = i ?? image(light: false)
        forgetIcon(app)
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @AppStorage(AppModel.checksOwn) private var checksOwn = true
    @StateObject private var form = Choices()

    final class Choices: ObservableObject {
        let before = Language.chosen
        @Published var language = Language.chosen { didSet { Language.chosen = language } }
        @Published var isLight = UserDefaults.standard.bool(forKey: "jasna-ikona")
    }

    var body: some View {
        Form {
            Section(L("Wygląd")) {
                Picker(L("Język"), selection: $form.language) { ForEach(Language.allCases, id: \.self) { Text($0.title).tag($0) } }
                if form.language != form.before {
                    HStack {
                        Text(L("Zmiana zadziała po ponownym uruchomieniu.")).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Uruchom ponownie")) { model.restart() }.disabled(model.pending != nil || model.isInstalling)
                    }
                }
                LabeledContent(L("Ikona programu")) { HStack(spacing: 10) { choice(false, L("Ciemna")); choice(true, L("Jasna")) } }
            }
            Section(L("Aktualizacje NuboClean")) {
                Toggle(L("Sprawdzaj codziennie"), isOn: $checksOwn)
                LabeledContent(L("Wersja \(model.version)")) { Button(L("Sprawdź teraz")) { model.checkOwn(byUser: true); front() } }
            }
        }
        .formStyle(.grouped).frame(width: 480).fixedSize(horizontal: false, vertical: true).buttonStyle(NuboButton())
    }

    private func choice(_ light: Bool, _ name: String) -> some View {
        let isChosen = form.isLight == light
        return Button { form.isLight = light; AppIcon.choose(light: light) } label: {
            VStack(spacing: 4) {
                if let i = AppIcon.image(light: light) { Image(nsImage: i).resizable().frame(width: 64, height: 64) }
                Text(name).font(.callout.weight(isChosen ? .semibold : .regular))
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(isChosen ? Color.accentColor.opacity(0.14) : .clear, in: .rect(cornerRadius: 12, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(isChosen ? Color.accentColor : .primary.opacity(0.1), lineWidth: isChosen ? 1.5 : 1) }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).hand().accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// Okno aktualizacji pokazuje się w głównym oknie programu.
    private func front() { NSApp.windows.first { $0.isVisible && $0.frame.width > 800 }?.makeKeyAndOrderFront(nil) }
}
