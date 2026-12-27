import AppKit
import IOKit
import SwiftUI
import CleanCore

/// Dane o dysku i Macu. Tylko odczyt z systemu, nic nie jest zapisywane ani wysyłane.
struct MacInfo {
    var disk = L("Dysk"), total: Int64 = 0, free: Int64 = 0
    var model = "Mac", facts: [(icon: String, name: String, value: String)] = []
    var used: Int64 { max(total - free, 0) }

    static func read() -> MacInfo {
        var m = MacInfo()
        // Wolne miejsce liczone tak jak w Finderze: razem z tym, co macOS sam zwolni w razie potrzeby.
        if let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            m.disk = v.volumeName ?? m.disk
            m.total = Int64(v.volumeTotalCapacity ?? 0)
            m.free = v.volumeAvailableCapacityForImportantUsage ?? 0
        }
        let product = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        if let d = property(product, "product-name") as? Data, let s = String(data: d.prefix { $0 != 0 }, encoding: .utf8), !s.isEmpty { m.model = s }
        else { m.model = text("hw.model") ?? m.model }
        if product != 0 { IOObjectRelease(product) }

        let info = ProcessInfo.processInfo, os = info.operatingSystemVersion
        if let chip = text("machdep.cpu.brand_string") { m.facts.append(("cpu", L("Procesor"), "\(chip), \(plural(info.processorCount, "rdzeń", "rdzenie", "rdzeni"))")) }
        m.facts.append(("memorychip", L("Pamięć"), "\(info.physicalMemory / 1_073_741_824) GB"))
        m.facts.append(("apple.logo", L("System"), "macOS \(os.majorVersion).\(os.minorVersion)" + (os.patchVersion > 0 ? ".\(os.patchVersion)" : "")))
        var boot = timeval(), size = MemoryLayout<timeval>.size
        if sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 {
            let f = DateComponentsFormatter()
            f.unitsStyle = .full; f.maximumUnitCount = 2; f.allowedUnits = [.month, .day, .hour, .minute]
            var c = Calendar.current; c.locale = Locale(identifier: isEnglish ? "en_US" : "pl_PL"); f.calendar = c
            if let s = f.string(from: Date(timeIntervalSince1970: Double(boot.tv_sec)), to: Date()) { m.facts.append(("power", L("Działa bez restartu"), s)) }
        }
        let battery = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if battery != 0 {
            if let now = property(battery, "CurrentCapacity") as? Int, let cycles = property(battery, "CycleCount") as? Int {
                m.facts.append(("battery.100percent", L("Bateria"), "\(now)%, \(plural(cycles, "cykl", "cykle", "cykli"))"))
            }
            IOObjectRelease(battery)
        }
        return m
    }

    private static func property(_ e: io_registry_entry_t, _ key: String) -> Any? {
        e == 0 ? nil : IORegistryEntryCreateCFProperty(e, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
    private static func text(_ name: String) -> String? {
        var n = 0
        guard sysctlbyname(name, nil, &n, nil, 0) == 0, n > 1 else { return nil }
        var b = [UInt8](repeating: 0, count: n)
        guard sysctlbyname(name, &b, &n, nil, 0) == 0 else { return nil }
        return String(decoding: b.prefix { $0 != 0 }, as: UTF8.self)
    }
}

/// Ekran startowy.
struct OverviewView: View {
    @ObservedObject var model: AppModel
    let blue = Color(red: 0.27, green: 0.55, blue: 0.99), violet = Color(red: 0.60, green: 0.38, blue: 0.97), mint = Color(red: 0.20, green: 0.78, blue: 0.68)

    var body: some View {
        Page(model: model, screen: .overview, isBusy: model.isMeasuring) { ScrollView {
            VStack(spacing: 14) {
                disk
                HStack(alignment: .top, spacing: 14) { cleanable; saved }.fixedSize(horizontal: false, vertical: true)
                mac
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        } }
    }

    // MARK: Dysk

    private var disk: some View {
        let m = model.mac, all = Double(max(m.total, 1)), used = Double(m.used) / all, ready = min(Double(model.ready) / all, used)
        return HStack(spacing: 28) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 18)
                Circle().trim(from: 0, to: used).stroke(AngularGradient(colors: [blue, violet], center: .center, startAngle: .zero, endAngle: .degrees(360 * used)), style: StrokeStyle(lineWidth: 18, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if model.ready >= 10_000_000 {
                    // Mały kawałek na końcu łuku; bardzo małe wartości i tak mają być widoczne.
                    Circle().trim(from: used - max(ready, 0.012), to: used).stroke(mint, style: StrokeStyle(lineWidth: 18, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                VStack(spacing: 0) {
                    Text(used.formatted(.percent.precision(.fractionLength(0)))).font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(L("zajęte")).font(.note).foregroundStyle(.secondary)
                }
            }
            .frame(width: 140, height: 140).padding(9)
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(bytes(m.free)) wolnego").font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    Text(L("z \(bytes(m.total)) na dysku \(m.disk)")).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 7) {
                    legend(AnyShapeStyle(LinearGradient(colors: [blue, violet], startPoint: .leading, endPoint: .trailing)), L("Zajęte"), bytes(m.used))
                    legend(AnyShapeStyle(mint), L("Można od razu posprzątać"), model.isMeasuring && model.ready == 0 ? "sprawdzam…" : bytes(model.ready))
                    legend(AnyShapeStyle(.quaternary), L("Wolne"), bytes(m.free))
                }
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    private func legend(_ color: AnyShapeStyle, _ name: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(name).frame(width: 190, alignment: .leading)
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.row).accessibilityElement(children: .combine)
    }

    // MARK: Do posprzątania

    private var cleanable: some View {
        VStack(alignment: .leading, spacing: 6) {
            head(L("Do posprzątania"), "sparkles")
            row(.junk, L("Zbędne pliki"))
            row(.caches, L("Pamięć podręczna"))
            row(.leftovers, L("Resztki do przejrzenia"))
            Spacer(minLength: 0)
        }
        .card()
    }

    private func row(_ s: Screen, _ title: String) -> some View {
        Button { model.sidebar = s } label: {
            HStack {
                Text(title).lineLimit(1)
                Spacer()
                if let g = model.groups[s] { Text(bytes(g.reduce(0) { $0 + $1.total })).monospacedDigit().foregroundStyle(.secondary) } else { ProgressView().controlSize(.small) }
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .font(.row).padding(.vertical, 6).padding(.horizontal, 8).contentShape(.rect)
        }
        .buttonStyle(.plain).hoverable(radius: 8).padding(.horizontal, -8)
    }

    // MARK: Odzyskane

    private var saved: some View {
        let s = model.savings
        return VStack(alignment: .leading, spacing: 6) {
            head(L("Odzyskane z NuboClean"), "arrow.up.trash")
            Text(s.freed == 0 ? "0 kB" : bytes(s.freed)).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(LinearGradient(colors: [blue, violet], startPoint: .leading, endPoint: .trailing))
            Text(s.count == 0 ? L("Tu zobaczysz, ile miejsca udało się zwolnić.") : L("Usunięto już \(elements(s.count)).")).foregroundStyle(.secondary)
            if let c = s.copies, c > 100_000_000 { Text(L("Do tego \(bytes(c)) kopii, które nie zajmowały osobnego miejsca.")).font(.note).foregroundStyle(.secondary) }
            if s.inTrash > 0 { Label(L("W Koszu czeka jeszcze \(bytes(s.inTrash))"), systemImage: "trash").foregroundStyle(.secondary) }
            Spacer(minLength: 4)
            HStack {
                Button(L("Historia")) { model.sidebar = .history }
                if s.inTrash > 0 { Button(L("Otwórz Kosz")) { model.openTrash() } }
            }
        }
        .font(.row).card()
    }

    // MARK: Ten Mac

    private var mac: some View {
        VStack(alignment: .leading, spacing: 12) {
            head(model.mac.model, model.mac.model.contains("Book") ? "laptopcomputer" : "desktopcomputer")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), spacing: 16, alignment: .leading)], alignment: .leading, spacing: 14) {
                ForEach(model.mac.facts, id: \.name) { f in
                    HStack(spacing: 10) {
                        Image(systemName: f.icon).font(.system(size: 17)).foregroundStyle(.secondary).frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.name).font(.note).foregroundStyle(.secondary)
                            Text(f.value).font(.row).lineLimit(1).minimumScaleFactor(0.8)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .card()
    }

    private func head(_ title: String, _ image: String) -> some View {
        Label(title, systemImage: image).font(.system(size: 15, weight: .semibold)).padding(.bottom, 2)
    }
}
