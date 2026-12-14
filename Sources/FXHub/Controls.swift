import AppKit
import FuzzyCore
import SwiftUI

enum Theme {
    static func rgb(_ v: UInt32) -> Color {
        Color(red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let v = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
    static let background = adaptive(0xE6E3DC, 0x1C1B19)
    static let panel = adaptive(0xF7F6F2, 0x2A2926)
    static let field = adaptive(0xFFFFFF, 0x201F1D)
    static let ink = adaptive(0x2B2B2B, 0xE6E3DC)
    static let muted = adaptive(0x777777, 0x8E8C87)
    static let line: CGFloat = 1.5
    static let green = rgb(0x2E9E4F)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

private struct BoardScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}

extension EnvironmentValues {
    var boardScale: CGFloat {
        get { self[BoardScaleKey.self] }
        set { self[BoardScaleKey.self] = newValue }
    }
}

struct FlatBar: View {
    let param: Param
    let color: Color
    let onChange: (Float) -> Void
    let onCommit: () -> Void
    @Environment(\.boardScale) private var s
    @State private var dragging = false
    @State private var fineAnchor: (value: Float, x: CGFloat)?
    @State private var hovering = false

    private var span: Float { param.range.upperBound - param.range.lowerBound }

    private var fraction: CGFloat {
        CGFloat(max(0, min(1, (param.value - param.range.lowerBound) / span)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5 * s) {
            HStack(spacing: 4 * s) {
                Text(param.label.uppercased())
                    .font(Theme.mono(10 * s, .medium))
                    .tracking(0.5 * s)
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                Text(param.display)
                    .font(Theme.mono(10 * s))
                    .foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.field)
                    Rectangle().fill(color).frame(width: g.size.width * fraction)
                }
                .clipShape(RoundedRectangle(cornerRadius: 2 * s))
                .overlay(RoundedRectangle(cornerRadius: 2 * s).strokeBorder(Theme.ink, lineWidth: hovering || dragging ? Theme.line : 1))
                .frame(height: 12 * s)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(drag(width: g.size.width))
            }
            .frame(height: 20 * s)
            .onHover { hovering = $0 }
        }
        .help("\(param.label): click or drag, Shift for fine steps, double-click to reset")
        .accessibilityElement()
        .accessibilityLabel(param.label)
        .accessibilityValue(param.display)
        .accessibilityAdjustableAction { dir in
            let step = span / 20
            onChange(param.value + (dir == .increment ? step : -step))
            onCommit()
        }
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { g in
                dragging = true
                let next: Float
                if NSEvent.modifierFlags.contains(.shift) {
                    if fineAnchor == nil { fineAnchor = (param.value, g.location.x) }
                    next = fineAnchor!.value + Float((g.location.x - fineAnchor!.x) / max(width, 1)) * span * 0.15
                } else {
                    fineAnchor = nil
                    next = param.range.lowerBound + Float(g.location.x / max(width, 1)) * span
                }
                onChange(max(param.range.lowerBound, min(param.range.upperBound, next)))
            }
            .onEnded { _ in
                dragging = false
                fineAnchor = nil
                if NSApp.currentEvent?.clickCount == 2 {
                    Log.info("bar \(param.key) reset to default")
                    onChange(param.defaultValue)
                }
                onCommit()
            }
    }
}

struct OnButton: View {
    let on: Bool
    let action: () -> Void
    @Environment(\.boardScale) private var s
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(on ? "ON" : "OFF")
                .font(Theme.mono(11 * s, .medium))
                .foregroundStyle(on ? Theme.panel : Theme.ink)
                .frame(width: 52 * s, height: 22 * s)
                .background(RoundedRectangle(cornerRadius: 2 * s).fill(on ? Theme.ink : hovering ? Theme.ink.opacity(0.08) : Theme.field))
                .overlay(RoundedRectangle(cornerRadius: 2 * s).strokeBorder(Theme.ink, lineWidth: Theme.line))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(on ? "Turn off" : "Turn on")
        .accessibilityLabel(on ? "Turn off" : "Turn on")
    }
}

struct Segmented: View {
    let param: Param
    let names: [String]
    let onChange: (Float) -> Void
    let onCommit: () -> Void
    var showLabel = true
    @Environment(\.boardScale) private var s

    var body: some View {
        VStack(spacing: 4 * s) {
            HStack(spacing: 0) {
                ForEach(Array(names.enumerated()), id: \.offset) { i, name in
                    let on = Int(param.value.rounded()) == i
                    Button {
                        Log.info("choice \(param.key) -> \(name)")
                        onChange(Float(i))
                        onCommit()
                    } label: {
                        Text(name)
                            .font(Theme.mono(10.5 * s, on ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .padding(.horizontal, 5 * s)
                            .frame(maxWidth: .infinity)
                            .frame(height: 22 * s)
                            .background(on ? Theme.ink : Theme.field)
                            .foregroundStyle(on ? Theme.panel : Theme.ink)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 2 * s))
            .overlay(RoundedRectangle(cornerRadius: 2 * s).strokeBorder(Theme.ink, lineWidth: 1))
            if showLabel {
                Text(param.label.uppercased())
                    .font(Theme.mono(10 * s, .medium))
                    .tracking(0.5 * s)
                    .foregroundStyle(Theme.ink)
            }
        }
    }
}

struct ParamControl: View {
    @ObservedObject var model: AppModel
    let pedal: Pedal
    let param: Param
    let color: Color

    var body: some View {
        if case .choice(let names) = param.style {
            Segmented(param: param, names: names, onChange: { model.set(param, $0) }, onCommit: { model.committed(pedal, param) })
        } else {
            FlatBar(param: param, color: color, onChange: { model.set(param, $0) }, onCommit: { model.committed(pedal, param) })
        }
    }
}

@MainActor
final class MenuAction: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire() { run() }
}

@MainActor
enum PopMenu {
    private static var targets: [MenuAction] = []

    static func show(_ items: [(title: String, color: Color?, run: () -> Void)]) {
        let menu = NSMenu()
        targets = []
        for item in items {
            let target = MenuAction(item.run)
            targets.append(target)
            let mi = NSMenuItem(title: item.title, action: #selector(MenuAction.fire), keyEquivalent: "")
            mi.target = target
            if let color = item.color {
                let dot = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in
                    NSColor(color).setFill()
                    NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill()
                    return true
                }
                mi.image = dot
            }
            menu.addItem(mi)
        }
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}
