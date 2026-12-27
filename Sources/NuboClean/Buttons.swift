import SwiftUI

/// Czy kursor jest nad widokiem.
final class Hover: ObservableObject { @Published var isOn = false }

/// Wszystkie przyciski programu: ten sam kształt co wyszukiwarka i przełącznik u góry.
struct NuboButton: ButtonStyle {
    enum Kind { case normal, main, danger }
    var kind = Kind.normal

    func makeBody(configuration: Configuration) -> some View { Face(kind: kind, configuration: configuration) }

    private struct Face: View {
        let kind: Kind
        let configuration: Configuration
        @StateObject private var hover = Hover()
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.controlSize) private var size
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            let isSmall = size == .small || size == .mini, isHovered = hover.isOn && isEnabled
            let shape = RoundedRectangle(cornerRadius: isSmall ? 8 : 10, style: .continuous)
            configuration.label
                .font(.system(size: isSmall ? 12 : 13, weight: .medium)).lineLimit(1).foregroundStyle(text(isHovered))
                .padding(.horizontal, isSmall ? 10 : 14).frame(height: isSmall ? 25 : Tool.height)
                .background(fill(isHovered), in: shape)
                // Pod kursorem przycisk ciemnieje, a w trybie ciemnym jaśnieje. Wciśnięty jeszcze bardziej.
                // Główny jest jasny i pod kursorem wypełnia się kolorem.
                .overlay { shape.fill(.primary.opacity(configuration.isPressed ? 0.16 : isHovered && kind != .main ? 0.08 : 0)).allowsHitTesting(false) }
                .contentShape(shape).hand()
                .onHover { hover.isOn = $0 }
                .animation(.easeOut(duration: 0.12), value: isHovered)
        }

        private func text(_ isHovered: Bool) -> AnyShapeStyle {
            if !isEnabled { return AnyShapeStyle(.tertiary) }
            switch kind {
            case .normal: return AnyShapeStyle(.primary)
            case .main:
                if isHovered { return AnyShapeStyle(.white) }
                // Na ciemnym tle sam niebieski byłby słabo czytelny.
                return AnyShapeStyle(scheme == .dark ? Color.accentColor.mixed(with: .white, 0.35) : Color.accentColor)
            case .danger: return AnyShapeStyle(.red)
            }
        }
        private func fill(_ isHovered: Bool) -> AnyShapeStyle {
            if !isEnabled { return AnyShapeStyle(.quaternary.opacity(0.45)) }
            switch kind {
            case .normal: return AnyShapeStyle(.quaternary.opacity(0.7))
            case .main: return AnyShapeStyle(Color.accentColor.opacity(isHovered ? 1 : scheme == .dark ? 0.28 : 0.14))
            case .danger: return AnyShapeStyle(Color.red.opacity(0.13))
            }
        }
    }
}

private extension Color {
    func mixed(with other: NSColor, _ part: CGFloat) -> Color { Color(nsColor: NSColor(self).blended(withFraction: part, of: other) ?? NSColor(self)) }
}

extension View {
    /// Najważniejszy przycisk na ekranie.
    func prominent() -> some View { buttonStyle(NuboButton(kind: .main)) }
    /// Delikatne podświetlenie pod kursorem dla ikon i wierszy, które można kliknąć.
    func hoverable(radius: CGFloat = 10) -> some View { modifier(HoverFill(radius: radius)) }
}

extension View {
    /// Kursor zmienia się w rączkę nad tym, co można kliknąć. Nad wyszarzonym zostaje strzałka.
    func hand(_ isClickable: Bool = true) -> some View { modifier(Hand(isClickable: isClickable)) }
}

private struct Hand: ViewModifier {
    let isClickable: Bool
    @Environment(\.isEnabled) private var isEnabled
    @StateObject private var hover = Hover()

    func body(content: Content) -> some View {
        let isOn = isClickable && isEnabled
        if #available(macOS 15, *) { content.pointerStyle(isOn ? .link : nil) } else {
            content.onHover { inside in
                guard inside != hover.isOn, isOn || hover.isOn else { return }
                hover.isOn = inside
                if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
            }
            .onDisappear { if hover.isOn { hover.isOn = false; NSCursor.pop() } }
        }
    }
}

private struct HoverFill: ViewModifier {
    let radius: CGFloat
    @StateObject private var hover = Hover()
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View {
        let isOn = hover.isOn && isEnabled
        content
            .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).fill(.primary.opacity(isOn ? 0.08 : 0)).allowsHitTesting(false) }
            .hand().onHover { hover.isOn = $0 }
            .animation(.easeOut(duration: 0.12), value: isOn)
    }
}

/// macOS zostawia kursor w polu tekstowym, dopóki nie kliknie się innego pola. Tu wystarczy kliknąć gdziekolwiek obok.
@MainActor enum FieldRelease {
    private static var monitor: Any?
    static func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { e in
            if let w = e.window, let editor = w.firstResponder as? NSTextView, editor.isFieldEditor, let field = editor.delegate as? NSView {
                // Z zapasem na lupkę i krzyżyk, które są obok samego tekstu.
                let area = field.convert(field.bounds, to: nil).insetBy(dx: -30, dy: -8)
                if !area.contains(e.locationInWindow) { w.makeFirstResponder(nil) }
            }
            return e
        }
    }
}
