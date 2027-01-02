// The bar's pills and capsules, panels, menu rows, number boxes and toolbar buttons.
// Shared with Repeat & Crop (same author, MIT), so the two apps look and work alike.

import AppKit
import SwiftUI

/// One pill: icon, then the value (one line, truncated in the middle when long).
struct BarPill<Icon: View>: View {
    let label: String
    let value: String
    let isOpen: Bool
    /// The left-side bar shows icons only (the value is in the tooltip).
    var showsValue = true
    let action: () -> Void
    @ViewBuilder let icon: () -> Icon

    /// The widest a value gets before it is shortened.
    static var maxValueWidth: CGFloat { 190 }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                icon().frame(minWidth: 18, minHeight: 18)
                if showsValue {
                    Text(value)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: Self.maxValueWidth, alignment: .leading)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .padding(.horizontal, showsValue ? 10 : 0)
            .frame(minWidth: 36, minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(RingedPlainButtonStyle(cornerRadius: 10))
        .focusEffectDisabled()
        .foregroundStyle(isOpen ? Color.accentColor : Color.primary)
        .background(isOpen ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .toolTip(showsValue ? label : "\(label): \(value)")
        .accessibilityLabel(label)
        .accessibilityValue(isOpen ? "\(value), open" : value)
    }
}

extension View {
    /// The look of the bar's capsules: the floating surface, border and shadow.
    func barCapsule(padding: CGFloat = 6, accent: Bool = false) -> some View {
        self.padding(padding)
            .background(Color.floatingSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .floatingBorder(16)
            .overlay {
                // The selection capsule's edge takes the accent color, as selected items do.
                if accent {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.55), lineWidth: 1)
                }
            }
            .shadow(color: .black.opacity(0.15), radius: 14, y: 6)
    }
}

/// The panel's pointer: a small triangle in the panel's color, pointing at the button
/// (down for the bottom bar, left for the side bar), with the border on its two sides.
struct PanelCaret: View {
    let edge: SwiftUI.Edge
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        PanelBackground()
            .clipShape(CaretShape(edge: edge))
            .overlay(CaretShape(edge: edge, open: true)
                .stroke(contrast == .increased ? AnyShapeStyle(Color.primary.opacity(0.6)) : AnyShapeStyle(.separator),
                        lineWidth: contrast == .increased ? 1 : 0.5))
    }
}

/// The panel's background: the system's frosted glass (popover thickness) under a tint
/// of the window color. The sheet under it is always white, which would turn dark mode's
/// glass gray, so dark mode takes more tint. The system makes the glass solid with
/// Reduce Transparency and stronger with Increase Contrast.
struct PanelBackground: View {
    /// How much of the window color lies over the glass, by mode.
    static let darkTint = 0.65
    static let lightTint = 0.3
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Rectangle().fill(.regularMaterial)
            Color(nsColor: .windowBackgroundColor).opacity(scheme == .dark ? Self.darkTint : Self.lightTint)
        }
    }
}

private struct CaretShape: Shape {
    let edge: SwiftUI.Edge
    /// Only the two sides, for the border (the base meets the panel).
    var open = false

    func path(in r: CGRect) -> Path {
        var p = Path()
        let (base1, tip, base2): (CGPoint, CGPoint, CGPoint) = edge == .bottom
            ? (CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.maxX, y: r.minY))
            : (CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.maxX, y: r.maxY))
        p.move(to: base1); p.addLine(to: tip); p.addLine(to: base2)
        if !open { p.closeSubpath() }
        return p
    }
}

extension View {
    /// The look every settings popover shares: a grouped form as tall as its content.
    func popoverForm() -> some View {
        formStyle(.grouped)
            // The panel draws the background (see `PanelBackground`).
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension Color {
    /// "#RRGGBB", as projects store it.
    var hex: String {
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .white
        let part = { (v: CGFloat) in max(0, min(255, Int((v * 255).rounded()))) }
        return String(format: "#%02x%02x%02x", part(c.redComponent), part(c.greenComponent), part(c.blueComponent))
    }

    init(hex: String) {
        let v = Int(hex.dropFirst(), radix: 16) ?? 0xFFFFFF
        self.init(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    /// Behind the sheet: in dark mode clearly darker than the sidebar and the bars.
    static let canvas = Color(nsColor: NSColor(name: "canvas") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed: 0.110, green: 0.094, blue: 0.106, alpha: 1) : NSColor(srgbRed: 0.945, green: 0.922, blue: 0.937, alpha: 1)
    })

    /// The floating bars (bottom bar, zoom): in dark mode lighter than the canvas.
    static let floatingSurface = Color(nsColor: NSColor(name: "floatingSurface") { a in
        // Fully opaque when Reduce Transparency is on.
        let opaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        return a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed: 0.204, green: 0.188, blue: 0.200, alpha: opaque ? 1 : 0.96) : NSColor(white: 1, alpha: opaque ? 1 : 0.9)
    })
}

/// The border of floating bars: stronger when Increase Contrast is on.
struct FloatingBorder: ViewModifier {
    var cornerRadius: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast
    func body(content: Content) -> some View {
        content.overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(contrast == .increased ? AnyShapeStyle(Color.primary.opacity(0.6)) : AnyShapeStyle(.separator),
                          lineWidth: contrast == .increased ? 1 : 0.5))
    }
}

extension View {
    func floatingBorder(_ cornerRadius: CGFloat) -> some View { modifier(FloatingBorder(cornerRadius: cornerRadius)) }
}

extension ToolbarContent {
    /// On macOS 26 and later, no shared glass capsule behind the item.
    @ToolbarContentBuilder
    func withoutGlass() -> some ToolbarContent {
        if #available(macOS 26, *) {
            sharedBackgroundVisibility(.hidden)
        } else {
            self
        }
    }
}

/// A quiet toolbar button: no fill until hovered or pressed, balanced padding. Every
/// toolbar action has the same weight.
struct ToolbarTextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration)
    }

    private struct StyledLabel: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .frame(minWidth: 28, minHeight: 26)
                .background(Color.primary.opacity(configuration.isPressed ? 0.16 : hovering && enabled ? 0.08 : 0),
                            in: RoundedRectangle(cornerRadius: 7))
                .contentShape(RoundedRectangle(cornerRadius: 7))
                .opacity(enabled ? 1 : 0.4)
                .overlay(SubtleFocusRing(cornerRadius: 7))
                .onHover { hovering = $0 }
        }
    }
}

/// Pushes the actions to the right edge now that the system title is hidden.
struct FlexibleToolbarSpace: ToolbarContent {
    var body: some ToolbarContent {
        if #available(macOS 26, *) {
            ToolbarSpacer(.flexible)
        } else {
            ToolbarItem(placement: .principal) { Spacer() }
        }
    }
}

/// A number in a bordered box with a stepper beside it, like the number fields in the
/// macOS Print dialog. Reads typed text on Return or when it loses focus; ↑ ↓ step
/// (⇧ for 10); VoiceOver can adjust it.
struct NumberBox: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let show: (Double) -> String
    let read: (String) -> Double?
    var width: CGFloat = 80
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 2) {
            TextField(title, text: $text)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: width)
                .focused($focused)
                .onSubmit(commit)
                .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
                .onAppear { text = show(value) }
                .onChange(of: value) { _, v in if !focused { text = show(v) } }
                .onChange(of: show(value)) { _, s in if !focused { text = s } }
                .onKeyPress(.upArrow, phases: [.down, .repeat]) { press in nudge(press.modifiers.contains(.shift) ? 10 : 1); return .handled }
                .onKeyPress(.downArrow, phases: [.down, .repeat]) { press in nudge(press.modifiers.contains(.shift) ? -10 : -1); return .handled }
                .accessibilityLabel(title)
                // VoiceOver's increment and decrement act on the field itself.
                .accessibilityAdjustableAction { direction in nudge(direction == .increment ? 1 : -1) }
            Stepper(title, onIncrement: { nudge(1) }, onDecrement: { nudge(-1) })
                .labelsHidden()
                .accessibilityHidden(true) // the field itself is adjustable with the arrow keys
        }
        .accessibilityElement(children: .contain)
    }

    private func nudge(_ steps: Double) {
        if focused, let typed = read(text), range.contains(typed) { value = typed }
        // Snap to the step grid, then move.
        let snapped = (value / step).rounded() * step
        let next = min(range.upperBound, max(range.lowerBound, snapped + steps * step))
        value = (next * 1e6).rounded() / 1e6
        text = show(value)
    }

    private func commit() {
        if let v = read(text), range.contains(v), v != value { value = v }
        text = show(value)
    }
}

/// Opaque popover background, readable in light and dark mode.
extension View {
    func popoverSurface() -> some View {
        background(Color(nsColor: .windowBackgroundColor))
    }
}

struct MenuRow<Content: View>: View {
    var action: () -> Void
    var selected = false
    /// Its submenu or section is open.
    var open = false
    /// For rows that open something: VoiceOver says expanded or collapsed.
    var expanded: Bool? = nil
    @ViewBuilder var content: () -> Content
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        let lit = hovering || focused || open
        Button(action: action) {
            HStack(spacing: 6) { content() }
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                .padding(.vertical, 1)
                // The system's selection colors keep contrast with any accent color.
                .foregroundStyle(lit ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor)) : AnyShapeStyle(.primary))
                .environment(\.menuRowLit, lit)
                .background(lit ? Color(nsColor: .selectedContentBackgroundColor) : .clear, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .focused($focused)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(expanded.map { $0 ? "expanded" : "collapsed" } ?? "")
    }
}

extension Color {
    /// The favorite star: orange in dark mode, a darker amber in light mode (contrast ≥ 3:1).
    static let favoriteStar = Color(nsColor: NSColor(name: "favoriteStar") { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .systemOrange : NSColor(srgbRed: 0.72, green: 0.40, blue: 0.0, alpha: 1)
    })
}

private struct MenuRowLitKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var menuRowLit: Bool {
        get { self[MenuRowLitKey.self] }
        set { self[MenuRowLitKey.self] = newValue }
    }
}

/// Secondary text in a menu row; white when the row is lit.
private struct MenuDim: ViewModifier {
    @Environment(\.menuRowLit) private var lit
    func body(content: Content) -> some View {
        content.foregroundStyle(lit ? AnyShapeStyle(Color(nsColor: .alternateSelectedControlTextColor).opacity(0.85)) : AnyShapeStyle(.secondary))
    }
}
extension View {
    func menuDim() -> some View { modifier(MenuDim()) }
}

/// The checkmark column, kept even when empty so names line up.
struct MenuCheck: View {
    let on: Bool
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
            .opacity(on ? 1 : 0).frame(width: 12).accessibilityHidden(true)
    }
}

struct MenuHeader: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.top, 4).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }
}

struct MenuSeparator: View {
    var body: some View { Divider().padding(.vertical, 5).padding(.horizontal, 6) }
}

/// An artwork thumbnail for lists (decorative: the name next to it is read instead).
struct ArtworkThumb: View {
    let image: CGImage?
    var height: CGFloat = 22
    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "questionmark.square.dashed").foregroundStyle(.secondary)
            }
        }
        .frame(width: height * 1.6, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .accessibilityHidden(true)
    }
}

/// Two-finger scrolling in any direction when zoomed: AppKit's scroll views lock to the
/// main axis of a gesture by default (`usesPredominantAxisScrolling`).
struct FreeScrolling: NSViewRepresentable {
    var found: (NSScrollView) -> Void = { _ in }
    func makeNSView(context: Context) -> NSView { let f = Finder(); f.found = found; return f }
    func updateNSView(_ view: NSView, context: Context) { (view as? Finder)?.apply() }

    final class Finder: NSView {
        var found: (NSScrollView) -> Void = { _ in }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }
        func apply() {
            guard let sv = enclosingScrollView else { return }
            sv.usesPredominantAxisScrolling = false
            found(sv)
        }
    }
}
