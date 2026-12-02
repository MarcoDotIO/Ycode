import Foundation
import Observation
import OVText
#if OPENVIEWS_RENAMED
import OpenViewsCore
#else
import SwiftUICore
#endif

// The font and colour panels (B6-OPENVIEWS round 2; owner decision 17,
// 2026-12-01: the Linux IDE builds Format ▸ Show Fonts and Show Colors).
// OpenViews API, not SwiftUI's: on the reference's platform these are
// AppKit's shared font and colour panels. Ycode-only UI, so designed to the
// HIG in the OS 26+ Liquid Glass language: a small utility window on the
// regular material, content in rounded cards (12-pt corners), capsule
// selection in the accent colour, a live preview at the top.
//
// How a change reaches a view: the panels send it to the current target,
// the text surface or colour well that last had focus (a surface whose
// client adopts `FontPanelTarget` / `ColorPanelTarget` becomes the target
// when it takes focus; a `ColorPicker` well when it is clicked; an app can
// set one itself). The panels live in windows of their own: an app adds
// `FontPanelWindow()` and `ColorPanelWindow()` to its scenes and opens them
// with `openWindow(id: FontPanelWindow.id)` (Show Fonts) and
// `openWindow(id: ColorPanelWindow.id)` (Show Colors).

/// A font as the font panel names it.
public struct FontPanelSelection: Hashable, Sendable {
    public var family: String
    /// The face within the family ("Regular", "Bold Italic").
    public var typeface: String
    public var size: CGFloat
    /// OpenType weight class of the face (400 regular, 700 bold).
    public var weight: Int
    public var isItalic: Bool

    public init(family: String, typeface: String = "Regular", size: CGFloat, weight: Int = 400, isItalic: Bool = false) {
        self.family = family
        self.typeface = typeface
        self.size = size
        self.weight = weight
        self.isItalic = isItalic
    }

    /// The font to draw it with.
    public var font: Font {
        let w = Font.Weight.ladder.min(by: { abs($0.1 - weight) < abs($1.1 - weight) })?.0 ?? .regular
        return Font.custom(family, size: size).weight(w).italic(isItalic)
    }
}

/// What the font panel changes (a text view; the Linux IDE's editor).
@MainActor
public protocol FontPanelTarget: AnyObject {
    /// The font to show when the panel opens or the target changes.
    var fontPanelSelection: FontPanelSelection? { get }
    func fontPanelChanged(_ selection: FontPanelSelection)
}

/// What the colour panel changes (a colour well, a text view).
@MainActor
public protocol ColorPanelTarget: AnyObject {
    var colorPanelColor: Color.Resolved? { get }
    func colorPanelChanged(_ color: Color.Resolved)
}

/// The panels' targets: the views their changes go to.
@MainActor
public enum EditingPanels {
    /// The font panel's target (the last focused text view that takes font changes).
    public static weak var fontTarget: (any FontPanelTarget)? {
        didSet { model.fontTargetChanged() }
    }
    /// The colour panel's target (the last clicked well or focused text view).
    public static weak var colorTarget: (any ColorPanelTarget)? {
        didSet { model.colorTargetChanged() }
    }

    static let model = EditingPanelModel()
}

@MainActor
@Observable
final class EditingPanelModel {
    var font = FontPanelSelection(family: "Noto Sans", size: 13)
    var color = Color.Resolved(red: 0, green: 0.48, blue: 1)

    func fontTargetChanged() {
        if let f = EditingPanels.fontTarget?.fontPanelSelection { font = f }
    }

    func colorTargetChanged() {
        if let c = EditingPanels.colorTarget?.colorPanelColor { color = c }
    }

    func setFont(_ f: FontPanelSelection) {
        font = f
        EditingPanels.fontTarget?.fontPanelChanged(f)
    }

    func setColor(_ c: Color.Resolved) {
        color = c
        EditingPanels.colorTarget?.colorPanelChanged(c)
    }
}

// MARK: - Look

enum PanelMetrics {
    static let corner: CGFloat = 12
    static let rowHeight: CGFloat = 22
    static let padding: CGFloat = 12
}

/// A rounded card on the panel's material.
struct PanelCard<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        content
            .background(RoundedRectangle(cornerRadius: PanelMetrics.corner).fill(scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: PanelMetrics.corner).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
}

/// A list of choices in a card, the chosen one on an accent capsule.
struct PanelChoiceList: View {
    let title: String
    let items: [String]
    let selected: String?
    let choose: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !title.isEmpty {
                Text(verbatim: title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            }
            PanelCard {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(items, id: \.self) { item in
                            let on = item == selected
                            Text(verbatim: item)
                                .font(.system(size: 12))
                                .lineLimit(1)
                                .foregroundStyle(on ? Color.white : Color.primary)
                                .frame(maxWidth: .infinity, minHeight: PanelMetrics.rowHeight, alignment: .leading)
                                .padding(.horizontal, 8)
                                .background(Capsule().fill(on ? Color.accentColor : Color.clear))
                                .contentShape(Rectangle())
                                .onTapGesture { choose(item) }
                                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                    .padding(4)
                }
            }
        }
    }
}

// MARK: - Font panel

/// The font panel: a preview, then family, typeface and size.
public struct FontPanel: View {
    public init() {}

    public var body: some View {
        let m = EditingPanels.model
        let faces = FontPanelCatalog.faces
        let families = faces.keys.sorted()
        // A family the catalog lacks shows as its first family.
        let family = faces[m.font.family] != nil ? m.font.family : (families.first ?? m.font.family)
        let typefaces = (faces[family] ?? []).map(\.name)
        VStack(alignment: .leading, spacing: PanelMetrics.padding) {
            PanelCard {
                Text(verbatim: "The quick brown fox jumps over the lazy dog")
                    .font(m.font.font)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .padding(PanelMetrics.padding)
            }
            .accessibilityLabel("Preview")
            HStack(alignment: .top, spacing: PanelMetrics.padding) {
                PanelChoiceList(title: "Family", items: families, selected: family) { fam in
                    let face = (faces[fam] ?? []).min { abs($0.weight - m.font.weight) + ($0.italic == m.font.isItalic ? 0 : 1000)
                        < abs($1.weight - m.font.weight) + ($1.italic == m.font.isItalic ? 0 : 1000) }
                    m.setFont(FontPanelSelection(family: fam, typeface: face?.name ?? "Regular", size: m.font.size,
                                                 weight: face?.weight ?? 400, isItalic: face?.italic ?? false))
                }
                .frame(maxWidth: .infinity)
                PanelChoiceList(title: "Typeface", items: typefaces, selected: m.font.typeface) { name in
                    guard let face = faces[family]?.first(where: { $0.name == name }) else { return }
                    m.setFont(FontPanelSelection(family: family, typeface: name, size: m.font.size,
                                                 weight: face.weight, isItalic: face.italic))
                }
                .frame(width: 140)
                FontSizeColumn(size: m.font.size) { s in
                    var f = m.font
                    f.size = s
                    m.setFont(f)
                }
                .frame(width: 72)
            }
            .frame(height: 220)
        }
        .padding(PanelMetrics.padding)
        .frame(minWidth: 460)
        .background(.regularMaterial)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Fonts")
    }
}

/// The size field over a list of the usual sizes.
struct FontSizeColumn: View {
    let size: CGFloat
    let set: (CGFloat) -> Void
    @State private var text = ""
    static let sizes: [CGFloat] = [9, 10, 11, 12, 13, 14, 18, 24, 36, 48, 64, 72]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: "Size").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            TextField("Size", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if let v = Double(text), v >= 1, v <= 512 { set(CGFloat(v)) } }
                .onAppear { text = Self.label(size) }
                .onChange(of: size) { _, s in text = Self.label(s) }
            PanelChoiceList(title: "", items: Self.sizes.map(Self.label), selected: Self.label(size)) { s in
                if let v = Double(s) { set(CGFloat(v)) }
            }
        }
    }

    static func label(_ s: CGFloat) -> String { s == s.rounded() ? String(Int(s)) : String(format: "%.1f", Double(s)) }
}

/// The families and faces the panel offers (the catalog's, refused
/// families left out).
@MainActor
enum FontPanelCatalog {
    struct Face: Hashable { let name: String; let weight: Int; let italic: Bool }

    static var faces: [String: [Face]] {
        var out: [String: [Face]] = [:]
        for f in FontCatalog.shared.registeredFaces where !FontCatalog.isRefused(family: f.familyName) {
            let face = Face(name: f.styleName.isEmpty ? "Regular" : f.styleName, weight: f.traits.weight, italic: f.traits.isItalic)
            if !(out[f.familyName]?.contains(face) ?? false) { out[f.familyName, default: []].append(face) }
        }
        for k in out.keys { out[k]?.sort { ($0.italic ? 1 : 0, $0.weight) < ($1.italic ? 1 : 0, $1.weight) } }
        return out
    }
}

// MARK: - Colour panel

/// The colour panel: a hue and saturation wheel, brightness and opacity
/// sliders, the hex code and the current colour.
public struct ColorPanel: View {
    public init() {}

    public var body: some View {
        let m = EditingPanels.model
        let hsb = ColorMath.hsb(m.color)
        VStack(spacing: PanelMetrics.padding) {
            HStack(spacing: PanelMetrics.padding) {
                ColorWheel(hue: hsb.h, saturation: hsb.s, brightness: hsb.b) { h, s in
                    m.setColor(ColorMath.color(h: h, s: s, b: max(hsb.b, 0.05), opacity: Double(m.color.opacity)))
                }
                .frame(width: 168, height: 168)
                VStack(alignment: .leading, spacing: 8) {
                    RoundedRectangle(cornerRadius: PanelMetrics.corner)
                        .fill(Color(m.color))
                        .frame(height: 44)
                        .overlay(RoundedRectangle(cornerRadius: PanelMetrics.corner).strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
                        .accessibilityLabel("Current colour")
                    HexField(color: m.color) { m.setColor($0) }
                }
                .frame(width: 120)
            }
            PanelCard {
                VStack(spacing: 6) {
                    PanelSlider(title: "Brightness", value: hsb.b) { m.setColor(ColorMath.color(h: hsb.h, s: hsb.s, b: $0, opacity: Double(m.color.opacity))) }
                    PanelSlider(title: "Opacity", value: Double(m.color.opacity)) { v in
                        var c = m.color
                        c.opacity = Float(v)
                        m.setColor(c)
                    }
                }
                .padding(PanelMetrics.padding)
            }
        }
        .padding(PanelMetrics.padding)
        .frame(width: 324)
        .background(.regularMaterial)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Colors")
    }
}

struct PanelSlider: View {
    let title: String
    let value: Double
    let set: (Double) -> Void
    var body: some View {
        HStack {
            Text(verbatim: title).font(.system(size: 11)).foregroundStyle(.secondary).frame(width: 70, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { set($0) }), in: 0...1)
            Text(verbatim: "\(Int((value * 100).rounded())) %").font(.system(size: 11).monospacedDigit()).frame(width: 40, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The hex code ("#RRGGBB"); Return applies a typed one.
struct HexField: View {
    let color: Color.Resolved
    let set: (Color.Resolved) -> Void
    @State private var text = ""
    var body: some View {
        TextField("Hex", text: $text)
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12).monospaced())
            .onSubmit {
                if var c = ColorMath.parseHex(text) {
                    c.opacity = color.opacity
                    set(c)
                }
            }
            .onAppear { text = ColorMath.hex(color) }
            .onChange(of: color) { _, c in text = ColorMath.hex(c) }
    }
}

/// Hue round the circle, saturation out from the centre; a drag picks.
struct ColorWheel: View {
    let hue: Double
    let saturation: Double
    let brightness: Double
    let pick: (Double, Double) -> Void

    var body: some View {
        GeometryReader { g in
            let r = min(g.size.width, g.size.height) / 2
            let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            ZStack {
                Circle().fill(AngularGradient(colors: (0...12).map { Color(hue: Double($0) / 12, saturation: 1, brightness: 1) }, center: .center))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: r))
                Circle().fill(Color.black.opacity(1 - brightness))
                Circle().strokeBorder(Color.white, lineWidth: 2)
                    .frame(width: 12, height: 12)
                    .shadow(color: .black.opacity(0.4), radius: 1)
                    .position(x: c.x + cos(hue * 2 * .pi) * saturation * r, y: c.y + sin(hue * 2 * .pi) * saturation * r)
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let dx = v.location.x - c.x, dy = v.location.y - c.y
                var a = atan2(dy, dx) / (2 * .pi)
                if a < 0 { a += 1 }
                pick(a, min(1, hypot(dx, dy) / r))
            })
        }
        .accessibilityLabel("Colour wheel")
    }
}

enum ColorMath {
    static func hsb(_ c: Color.Resolved) -> (h: Double, s: Double, b: Double) {
        let r = Double(c.red), g = Double(c.green), b = Double(c.blue)
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h = 0.0
        if d > 0 {
            if mx == r { h = ((g - b) / d).truncatingRemainder(dividingBy: 6) } else if mx == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, mx > 0 ? d / mx : 0, mx)
    }

    static func color(h: Double, s: Double, b: Double, opacity: Double) -> Color.Resolved {
        let i = Int((h * 6).rounded(.down)) % 6, f = h * 6 - (h * 6).rounded(.down)
        let p = b * (1 - s), q = b * (1 - f * s), t = b * (1 - (1 - f) * s)
        let (r, g, bl): (Double, Double, Double)
        switch i {
        case 0: (r, g, bl) = (b, t, p)
        case 1: (r, g, bl) = (q, b, p)
        case 2: (r, g, bl) = (p, b, t)
        case 3: (r, g, bl) = (p, q, b)
        case 4: (r, g, bl) = (t, p, b)
        default: (r, g, bl) = (b, p, q)
        }
        return Color.Resolved(red: Float(r), green: Float(g), blue: Float(bl), opacity: Float(opacity))
    }

    static func hex(_ c: Color.Resolved) -> String {
        func h(_ v: Float) -> Int { Int((min(1, max(0, Double(v))) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", h(c.red), h(c.green), h(c.blue))
    }

    static func parseHex(_ s: String) -> Color.Resolved? {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return nil }
        return Color.Resolved(red: Float((v >> 16) & 0xFF) / 255, green: Float((v >> 8) & 0xFF) / 255, blue: Float(v & 0xFF) / 255)
    }
}

// MARK: - Colour well

/// A colour well (SwiftUI's `ColorPicker`): a click makes it the colour
/// panel's target and opens the panel (`ColorPanelWindow` must be one of
/// the app's scenes); the panel's changes set `selection`.
public struct ColorPicker<Label: View>: View {
    let selection: Binding<Color>
    let supportsOpacity: Bool
    let label: Label
    @Environment(\.openWindow) private var openWindow
    @Environment(\.self) private var environment
    @State private var well = ColorWellTarget()

    public init(selection: Binding<Color>, supportsOpacity: Bool = true, @ViewBuilder label: () -> Label) {
        self.selection = selection
        self.supportsOpacity = supportsOpacity
        self.label = label()
    }

    public var body: some View {
        let well = well, env = environment, binding = selection, opacity = supportsOpacity
        let _ = { well.read = { binding.wrappedValue.resolve(in: env) } }()
        let _ = { well.write = { c in
            var c = c
            if !opacity { c.opacity = 1 }
            binding.wrappedValue = Color(c)
        } }()
        HStack(spacing: 8) {
            label
            Button {
                EditingPanels.colorTarget = well
                openWindow(id: ColorPanelWindow.id)
            } label: {
                RoundedRectangle(cornerRadius: 6).fill(selection.wrappedValue)
                    .frame(width: 44, height: 23)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.2), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Colour well")
        }
    }
}

extension ColorPicker where Label == Text {
    public init(_ titleKey: LocalizedStringKey, selection: Binding<Color>, supportsOpacity: Bool = true) {
        self.init(selection: selection, supportsOpacity: supportsOpacity) { Text(titleKey) }
    }

    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, selection: Binding<Color>, supportsOpacity: Bool = true) {
        self.init(selection: selection, supportsOpacity: supportsOpacity) { Text(verbatim: String(title)) }
    }
}

@MainActor
final class ColorWellTarget: ColorPanelTarget {
    var read: () -> Color.Resolved? = { nil }
    var write: (Color.Resolved) -> Void = { _ in }
    var colorPanelColor: Color.Resolved? { read() }
    func colorPanelChanged(_ color: Color.Resolved) { write(color) }
}

// MARK: - Scenes

/// The font panel's window (Format ▸ Show Fonts opens it).
public struct FontPanelWindow: Scene {
    public static let id = "openviews.fonts"
    public init() {}
    public var body: some Scene {
        Window("Fonts", id: Self.id) { FontPanel() }
            .windowResizability(.contentSize)
    }
}

/// The colour panel's window (Format ▸ Show Colors opens it).
public struct ColorPanelWindow: Scene {
    public static let id = "openviews.colors"
    public init() {}
    public var body: some Scene {
        Window("Colors", id: Self.id) { ColorPanel() }
            .windowResizability(.contentSize)
    }
}
