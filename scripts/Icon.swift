// Rysuje ikonę NuboClean: pierścień jak ślad po przetarciu, w przerwie iskra, w środku kosz z cienkich linii.
// Uruchamia go make-icon.sh.
import AppKit
import SwiftUI

private let blue = Color(red: 0.16, green: 0.55, blue: 1.0), indigo = Color(red: 0.38, green: 0.45, blue: 0.99), violet = Color(red: 0.64, green: 0.36, blue: 0.97)
private let ink = LinearGradient(colors: [blue, indigo, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
private let paper = LinearGradient(colors: [.white, Color(red: 0.90, green: 0.93, blue: 1.0), Color(red: 0.95, green: 0.91, blue: 0.99)], startPoint: .topLeading, endPoint: .bottomTrailing)

/// Wersje kolorystyczne tego samego rysunku.
enum Style: String {
    /// Jasne tło, kolorowy znak.
    case jasna
    /// Fioletowe tło, biały znak.
    case fiolet
    /// To samo, ale tło zaczyna się niebieskim, jak pasek dysku w programie.
    case niebieskofiolet

    var isLight: Bool { self == .jasna }
    var tile: LinearGradient {
        switch self {
        case .jasna: paper
        case .fiolet: LinearGradient(colors: [Color(red: 0.70, green: 0.50, blue: 1.0), Color(red: 0.53, green: 0.31, blue: 0.95), Color(red: 0.36, green: 0.17, blue: 0.78)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .niebieskofiolet: LinearGradient(colors: [Color(red: 0.30, green: 0.58, blue: 1.0), Color(red: 0.42, green: 0.38, blue: 0.97), Color(red: 0.60, green: 0.27, blue: 0.92)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
    }
    var mark: LinearGradient { isLight ? ink : LinearGradient(colors: [.white, .white], startPoint: .top, endPoint: .bottom) }
    var glint: LinearGradient { isLight ? LinearGradient(colors: [violet, indigo], startPoint: .top, endPoint: .bottom) : mark }
    var border: Color { isLight ? Color(red: 0.55, green: 0.58, blue: 0.8).opacity(0.28) : .white.opacity(0.22) }
    /// Ślad po przetarciu: od przezroczystego do pełnego koloru.
    func trail(_ fade: Double) -> [Gradient.Stop] {
        let (a, b, c) = isLight ? (blue, indigo, violet) : (Color.white, .white, .white)
        return [.init(color: a.opacity(0), location: 0), .init(color: a.opacity(isLight ? fade : fade * 0.8), location: 0.25), .init(color: b.opacity(isLight ? 1 : 0.9), location: 0.5), .init(color: c, location: 0.8),
                .init(color: c, location: 0.88), .init(color: a.opacity(0), location: 0.881)]
    }
}

/// Boki i dno kosza.
struct Can: Shape {
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height, top = r.minY + h * 0.24
        var p = Path()
        p.move(to: CGPoint(x: r.minX + w * 0.12, y: top))
        p.addArc(tangent1End: CGPoint(x: r.minX + w * 0.20, y: r.maxY), tangent2End: CGPoint(x: r.maxX - w * 0.20, y: r.maxY), radius: w * 0.13)
        p.addArc(tangent1End: CGPoint(x: r.maxX - w * 0.20, y: r.maxY), tangent2End: CGPoint(x: r.maxX - w * 0.12, y: top), radius: w * 0.13)
        p.addLine(to: CGPoint(x: r.maxX - w * 0.12, y: top))
        return p
    }
}

/// Pokrywka z uchwytem.
struct Lid: Shape {
    func path(in r: CGRect) -> Path {
        let y = r.minY + r.height * 0.24, t = r.minY + r.height * 0.05, a = r.minX + r.width * 0.33, b = r.maxX - r.width * 0.33, round = r.width * 0.09
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: y)); p.addLine(to: CGPoint(x: r.maxX, y: y))
        p.move(to: CGPoint(x: a, y: y))
        p.addArc(tangent1End: CGPoint(x: a, y: t), tangent2End: CGPoint(x: b, y: t), radius: round)
        p.addArc(tangent1End: CGPoint(x: b, y: t), tangent2End: CGPoint(x: b, y: y), radius: round)
        p.addLine(to: CGPoint(x: b, y: y))
        return p
    }
}

struct Slats: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for k in [-0.12, 0.12] {
            p.move(to: CGPoint(x: r.midX + r.width * k, y: r.minY + r.height * 0.44))
            p.addLine(to: CGPoint(x: r.midX + r.width * k * 0.88, y: r.minY + r.height * 0.79))
        }
        return p
    }
}

struct Glint: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), tips = [CGPoint(x: r.midX, y: r.minY), CGPoint(x: r.maxX, y: r.midY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.minX, y: r.midY)]
        var p = Path()
        p.move(to: tips[0])
        for i in 1...4 {
            let a = tips[i - 1], b = tips[i % 4]
            p.addQuadCurve(to: b, control: CGPoint(x: c.x + (a.x + b.x - 2 * c.x) * 0.13, y: c.y + (a.y + b.y - 2 * c.y) * 0.13))
        }
        p.closeSubpath()
        return p
    }
}

struct CleanIcon: View {
    let size: Double
    /// Ile pikseli ma gotowy obrazek. Małe mają grubsze linie, bo cienkie bladną.
    let pixels: Int
    var style = Style.jasna

    /// Grubość pierścienia, szerokość kosza, grubość jego linii, wielkość iskry, siła jasnej części. Wszystko jako część boku.
    private var look: (ring: Double, bin: Double, line: Double, glint: Double, fade: Double) {
        switch pixels {
        case ...64: (0.064, 0.37, 0.048, 0.24, 0.62)
        case ...128: (0.055, 0.365, 0.041, 0.22, 0.60)
        default: (0.046, 0.36, 0.034, 0.20, 0.55)
        }
    }

    var body: some View {
        let s = size * 0.805, tile = RoundedRectangle(cornerRadius: s * 0.235, style: .continuous), l = look, d = s * 0.73
        let line = StrokeStyle(lineWidth: s * l.line, lineCap: .round, lineJoin: .round)
        ZStack {
            style.tile
            Circle().trim(from: 0.02, to: 0.80)
                .stroke(AngularGradient(stops: style.trail(l.fade), center: .center), style: StrokeStyle(lineWidth: s * l.ring, lineCap: .round))
                .rotationEffect(.degrees(-20)).frame(width: d, height: d)
            Glint().fill(style.glint)
                .frame(width: s * l.glint, height: s * l.glint).offset(x: d * 0.354, y: -d * 0.354)
            style.mark.mask {
                ZStack { Can().stroke(style: line); Lid().stroke(style: line); Slats().stroke(style: line) }
                    .frame(width: s * l.bin, height: s * l.bin * 1.14)
            }
        }
        .frame(width: s, height: s).clipShape(tile)
        .overlay { tile.strokeBorder(style.border, lineWidth: max(0.5, s * 0.005)) }
        .compositingGroup().shadow(color: .black.opacity(0.22), radius: size * 0.018, y: size * 0.010)
        .frame(width: size, height: size)
    }
}

@main
struct Maker {
    @MainActor static func main() throws {
        let folder = CommandLine.arguments[1], style = Style(rawValue: CommandLine.arguments.dropFirst(2).first ?? "") ?? .jasna
        for points in [32, 128, 256, 512] {
            // Rysunki 16 i 32 px macOS wkłada na szarą płytkę. Gdy ich nie ma, sam zmniejsza większy i płytki nie ma.
            for scale in points == 32 ? [2] : [1, 2] {
                let r = ImageRenderer(content: CleanIcon(size: Double(points), pixels: points * scale, style: style).environment(\.colorScheme, .light))
                r.scale = Double(scale)
                let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
                try NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: folder + "/" + name))
            }
        }
    }
}
