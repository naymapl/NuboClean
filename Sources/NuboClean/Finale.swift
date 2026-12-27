import AppKit
import SwiftUI

/// Kubeł zwężający się ku dołowi, z zaokrąglonymi rogami. Ten sam rysuje ikonę programu.
struct Bin: Shape {
    func path(in r: CGRect) -> Path {
        let inset = r.width * 0.10, c = r.width * 0.16
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX - inset, y: r.maxY), tangent2End: CGPoint(x: r.midX, y: r.maxY), radius: c)
        p.addArc(tangent1End: CGPoint(x: r.minX + inset, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: c)
        p.closeSubpath()
        return p
    }
}

/// Czteroramienna iskra.
struct Spark: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY)
        let tips = [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]
        var p = Path()
        p.move(to: tips[0])
        for i in 1...4 { p.addQuadCurve(to: tips[i % 4], control: CGPoint(x: c.x + (tips[i % 4].x + tips[i - 1].x - 2 * c.x) * 0.12, y: c.y + (tips[i % 4].y + tips[i - 1].y - 2 * c.y) * 0.12)) }
        return p
    }
}

/// Animacja po udanym usunięciu: pliki wpadają do kosza tak długo, jak trwa usuwanie, potem pokrywka się zamyka i lecą iskry.
/// Wygląd zależy tylko od czasu `t` i liczby plików, które mają wpaść.
struct Finale: View {
    let icons: [NSImage]
    let t: Double
    /// Ile ikon ma wpaść; nil, dopóki usuwanie trwa i nie wiadomo, kiedy się skończy.
    let drops: Int?

    static let most = 5
    private static let gap = 0.16, fall = 0.55, first = 0.30
    /// Chwila, w której wpadł ostatni plik i zamyka się pokrywka.
    static func shut(_ count: Int) -> Double { first + gap * Double(max(count, 1) - 1) + fall }
    /// Każda ikona wpada co najmniej raz, a po końcu usuwania wpadają już tylko te, które są w locie.
    static func drops(_ icons: Int, end: Double) -> Int { max(icons, Int(((end - first) / gap).rounded(.down)) + 1) }
    static func length(_ count: Int) -> Double { shut(count) + 1.3 }

    private static let sparks: [(x: Double, y: Double, size: Double, delay: Double)] = [
        (-108, -46, 24, 0), (106, -58, 32, 0.05), (-78, -84, 15, 0.12), (128, 6, 17, 0.14), (-128, 16, 15, 0.18), (72, -92, 13, 0.2), (-96, 62, 11, 0.24), (102, 58, 13, 0.26),
    ]
    private let colors = [Color(red: 0.27, green: 0.68, blue: 0.99), Color(red: 0.42, green: 0.47, blue: 0.98), Color(red: 0.66, green: 0.36, blue: 0.97)]

    private func part(_ from: Double, _ length: Double) -> Double { min(max((t - from) / length, 0), 1) }
    private func smooth(_ x: Double) -> Double { x * x * (3 - 2 * x) }
    /// Wyskok ponad cel i powrót.
    private func pop(_ x: Double) -> Double { x <= 0 ? 0 : 1 + 2.7 * pow(x - 1, 3) + 1.7 * pow(x - 1, 2) }

    /// Numery ikon, które są teraz w powietrzu.
    private var falling: [Int] {
        guard !icons.isEmpty else { return [] }
        let from = max(Int(((t - Self.first - Self.fall) / Self.gap).rounded(.down)), 0), to = min(Int(((t - Self.first) / Self.gap).rounded(.down)), (drops ?? .max) - 1)
        return from <= to ? Array(from...to) : []
    }

    var body: some View {
        let shut = drops.map(Self.shut) ?? .infinity
        let open = smooth(part(0.05, 0.28)) * (1 - smooth(part(shut, 0.20)))
        let bump = sin(part(shut + 0.14, 0.30) * .pi) * 0.05
        let gradient = LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        ZStack {
            Circle().fill(RadialGradient(colors: [colors[1].opacity(0.20), .clear], center: .center, startRadius: 10, endRadius: 115))
                .frame(width: 230, height: 230).scaleEffect(0.8 + 0.2 * pop(part(shut + 0.1, 0.5))).offset(y: 12)

            ForEach(falling, id: \.self) { n in
                let i = n % icons.count, x = part(Self.first + Self.gap * Double(n), Self.fall), side = Double(n % 2 == 0 ? -1 : 1) * Double(18 + 7 * i)
                Image(nsImage: icons[i]).resizable().frame(width: 40, height: 40)
                    .scaleEffect(1 - 0.35 * x)
                    .rotationEffect(.degrees(side * (1 - x)))
                    .offset(x: side * (1 - x), y: -112 + 132 * x * x)
                    .opacity(x <= 0 || x >= 1 ? 0 : min(x * 6, 1))
            }

            ZStack {
                Bin().fill(gradient).frame(width: 84, height: 88).offset(y: 34)
                ForEach([-1, 0, 1], id: \.self) { i in
                    Capsule().fill(.white).frame(width: 7, height: 50).rotationEffect(.degrees(Double(i) * 4)).offset(x: 20 * Double(i), y: 34)
                }
                ZStack {
                    UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10, style: .continuous).stroke(colors[1], lineWidth: 7).frame(width: 30, height: 18).offset(y: -9)
                    Capsule().fill(LinearGradient(colors: [colors[0], colors[1], colors[2].opacity(0.9)], startPoint: .leading, endPoint: .trailing)).frame(width: 100, height: 12)
                }
                .frame(width: 100, height: 12)
                .rotationEffect(.degrees(58 * open), anchor: .trailing)
                .offset(x: 8 * open, y: -21 - 4 * open)
            }
            .scaleEffect(x: 1 + bump, y: 1 - bump, anchor: .bottom)

            ForEach(Self.sparks.indices, id: \.self) { i in
                let s = Self.sparks[i], x = part(shut + 0.12 + s.delay, 0.55), out = 0.45 + 0.55 * smooth(x)
                Spark().fill(gradient).frame(width: s.size, height: s.size * 1.08)
                    .scaleEffect(max(pop(x), 0)).rotationEffect(.degrees(40 * (1 - x)))
                    .offset(x: s.x * out, y: s.y * out + 12).opacity(min(x * 4, 1))
            }
        }
        .frame(width: 300, height: 210)
        .accessibilityHidden(true)
    }
}

/// Cała plansza: animacja, doliczający się rozmiar i podpis. Ta sama w trakcie usuwania i po nim.
struct FinaleView: View {
    let icons: [NSImage]
    let start: Date
    /// Kiedy skończyło się usuwanie; nil, dopóki trwa.
    let end: Date?
    /// Po ostatniej klatce zostaje nieruchomy obraz, żeby nie zajmować procesora.
    let settled: Bool
    /// Czekamy na hasło: kosz stoi zamknięty.
    let held: Bool
    let title: String
    let size: Int64
    let note: String
    @Environment(\.accessibilityReduceMotion) private var still

    private var drops: Int? { end.map { Finale.drops(icons.count, end: $0.timeIntervalSince(start)) } }

    var body: some View {
        VStack(spacing: 6) {
            if held { frame(0, size) } else if settled || still { frame(drops.map(Finale.length) ?? 0, size) } else {
                TimelineView(.animation) { c in
                    let t = max(c.date.timeIntervalSince(start), 0), done = min(max((t - 0.3) / (Finale.shut(icons.count) - 0.1), 0), 1)
                    frame(t, max(Int64(Double(size) * (1 - pow(1 - done, 3))), min(size, 1000)))
                }
            }
            Text(title).font(.title3.weight(.semibold)).lineLimit(1).truncationMode(.middle)
            Text(note).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private func frame(_ t: Double, _ shown: Int64) -> some View {
        VStack(spacing: 4) {
            Finale(icons: icons, t: t, drops: drops)
            Text(shown == 0 ? "0 kB" : bytes(shown)).font(.system(size: 38, weight: .bold, design: .rounded)).monospacedDigit().accessibilityLabel(bytes(size))
        }
    }
}
