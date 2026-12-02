import Foundation
#if OPENVIEWS_RENAMED
import OpenViewsCore
#else
import SwiftUICore
#endif

// A bar of document tabs (B6-OPENVIEWS, for B6-TABS: editor tabs P-063 and
// window tabs P-032). OpenViews' own control, not SwiftUI API: SwiftUI's
// `TabView` switches between child views, while this is the row of tabs
// over one editor or window that the app keeps the documents for.
//
// Look and behaviour (inventory P-063, P-032; `specs/ui/control-states.md`
// §5; `specs/ide/editor-area.md` Tabs):
// - Capsule tabs share a recessed track equally; the selected tab is a
//   lighter capsule that slides to a newly selected tab (≈ 5 frames).
// - Pointing at a tab shows its close × at the leading end and its pin at
//   the trailing end in one frame, with no bezel; the selected tab always
//   shows them; a pinned tab always shows its pin.
// - The × (18 × 18) shows a 16 × 16 round bezel while the pointer is on it,
//   which fades out over ≈ 150 ms when the pointer leaves; held it darkens;
//   releasing outside it does not close.
// - A press selects the tab (on mouse-down).
// - A closed tab collapses (its width to nothing, ≈ 250 ms ease-out) while
//   the others widen.
// - After resting on a tab (1.1 s editor, ≈ 1.04 s window) a tooltip shows
//   the title in bold and the detail line (the group path).
// - Accessibility: a tab list of tabs (AT-SPI page tab list / page tab),
//   the selected one marked selected; each tab's close and pin are actions.
//
// Values the reference was not measured for (the light appearance, the
// editor tab's selected fill, label sizes) are best evidence, kept in
// `DocumentTabBarStyle.editor` / `.window` so that a spec update changes one line.

/// One tab of a `DocumentTabBar`.
public struct DocumentTabItem<ID: Hashable>: Identifiable {
    public var id: ID
    public var title: String
    public var isPinned: Bool
    /// The tooltip's bold first line (nil: no tooltip).
    public var helpTitle: String?
    /// The tooltip's second line (the group path).
    public var helpDetail: String?

    public init(id: ID, title: String, isPinned: Bool = false, helpTitle: String? = nil, helpDetail: String? = nil) {
        self.id = id
        self.title = title
        self.isPinned = isPinned
        self.helpTitle = helpTitle
        self.helpDetail = helpDetail
    }
}

/// A colour for each appearance.
public struct DocumentTabBarColor: Sendable, Equatable {
    public var dark: Color
    public var light: Color
    public init(dark: Color, light: Color) {
        self.dark = dark
        self.light = light
    }

    public init(darkHex: UInt32, lightHex: UInt32) {
        self.init(dark: Color(ycodeHex: darkHex), light: Color(ycodeHex: lightHex))
    }

    func resolve(_ scheme: ColorScheme) -> Color { scheme == .dark ? dark : light }
}

/// The geometry, colours and timing of a `DocumentTabBar`.
public struct DocumentTabBarStyle: Sendable, Equatable {
    /// The bar's height (the track fills it).
    public var barHeight: CGFloat
    public var tabHeight: CGFloat
    /// Between the track's edges and the tabs (leading/trailing).
    public var trackInset: CGFloat
    public var tabSpacing: CGFloat
    /// nil: capsules (half the tab's height).
    public var cornerRadius: CGFloat?
    public var trackFill: DocumentTabBarColor
    /// Unselected tabs (nil: none, the track shows).
    public var tabFill: DocumentTabBarColor?
    public var selectedFill: DocumentTabBarColor
    public var label: DocumentTabBarColor
    public var selectedLabel: DocumentTabBarColor
    public var fontSize: CGFloat
    public var closeButtonSize: CGFloat
    public var closeBezelSize: CGFloat
    /// The × bezel on an unselected and on the selected tab, and held.
    public var closeBezel: DocumentTabBarColor
    public var selectedCloseBezel: DocumentTabBarColor
    public var closeBezelHeld: DocumentTabBarColor
    public var closeBezelFade: TimeInterval
    public var showsPin: Bool
    /// The closed tab's collapse (ease-out).
    public var closeDuration: TimeInterval
    /// The selected capsule's slide to another tab.
    public var selectionDuration: TimeInterval
    public var tooltipDelay: TimeInterval
    /// Round 2: a removed tab waits this long before it collapses (the
    /// reference: the collapse runs +70 → +320 ms after ⌘W).
    public var closeDelay: TimeInterval = 0.07

    /// Editor tabs (P-063): 24-pt capsules on a #3F3F3F track; × and pin.
    /// Best evidence: the selected fill (#5D5D5D, from the window tabs),
    /// the light colours, the 30-pt bar and the 12-pt label.
    public static let editor = DocumentTabBarStyle(
        barHeight: 30, tabHeight: 24, trackInset: 3, tabSpacing: 2, cornerRadius: nil,
        trackFill: DocumentTabBarColor(darkHex: 0x3F3F3F, lightHex: 0xE3E3E3), tabFill: nil,
        selectedFill: DocumentTabBarColor(darkHex: 0x5D5D5D, lightHex: 0xFFFFFF),
        label: DocumentTabBarColor(darkHex: 0x9D9D9D, lightHex: 0x6E6E6E), selectedLabel: DocumentTabBarColor(darkHex: 0xE5E5E5, lightHex: 0x262626),
        fontSize: 12, closeButtonSize: 18, closeBezelSize: 16,
        closeBezel: DocumentTabBarColor(darkHex: 0x575757, lightHex: 0xD5D5D5), selectedCloseBezel: DocumentTabBarColor(darkHex: 0x606060, lightHex: 0xE3E3E3),
        closeBezelHeld: DocumentTabBarColor(darkHex: 0x686868, lightHex: 0xC7C7C7), closeBezelFade: 0.15, showsPin: true,
        closeDuration: 0.25, selectionDuration: 5.0 / 60, tooltipDelay: 1.1)

    /// Window tabs (P-032): 27-pt capsules in a track inset 8.5 pt;
    /// unselected #3D3D3D, selected #5D5D5D; × on hover, no pin. Best
    /// evidence: the track's own fill, the light colours, the 35-pt bar.
    public static let window = DocumentTabBarStyle(
        barHeight: 35, tabHeight: 27, trackInset: 8.5, tabSpacing: 2, cornerRadius: nil,
        trackFill: DocumentTabBarColor(darkHex: 0x2A2A2A, lightHex: 0xDCDCDC), tabFill: DocumentTabBarColor(darkHex: 0x3D3D3D, lightHex: 0xE8E8E8),
        selectedFill: DocumentTabBarColor(darkHex: 0x5D5D5D, lightHex: 0xFFFFFF),
        label: DocumentTabBarColor(darkHex: 0x9D9D9D, lightHex: 0x6E6E6E), selectedLabel: DocumentTabBarColor(darkHex: 0xBDBDBD, lightHex: 0x4A4A4A),
        fontSize: 12, closeButtonSize: 18, closeBezelSize: 16,
        closeBezel: DocumentTabBarColor(darkHex: 0x575757, lightHex: 0xD5D5D5), selectedCloseBezel: DocumentTabBarColor(darkHex: 0x6A6A6A, lightHex: 0xE3E3E3),
        closeBezelHeld: DocumentTabBarColor(darkHex: 0x747474, lightHex: 0xC7C7C7), closeBezelFade: 0.15, showsPin: false,
        closeDuration: 0.25, selectionDuration: 5.0 / 60, tooltipDelay: 1.04)
}

/// A row of document tabs; see the file's header.
public struct DocumentTabBar<ID: Hashable, Icon: View>: View {
    let items: [DocumentTabItem<ID>]
    let selection: Binding<ID?>
    let style: DocumentTabBarStyle
    let onClose: (@MainActor (ID) -> Void)?
    let onTogglePin: (@MainActor (ID) -> Void)?
    let icon: (DocumentTabItem<ID>) -> Icon
    /// Round 2: the app's pin glyph (nil: OpenViews' own drawing).
    var pinGlyph: (@MainActor (_ isPinned: Bool) -> AnyView)?

    /// OpenViews: draws each tab's pin with `glyph` (its argument: pinned),
    /// tinted with the tab's label colour.
    public func pinGlyph<G: View>(@ViewBuilder _ glyph: @escaping @MainActor (_ isPinned: Bool) -> G) -> DocumentTabBar {
        var copy = self
        copy.pinGlyph = { AnyView(glyph($0)) }
        return copy
    }

    /// - Parameters:
    ///   - onClose: the × was clicked (nil: no × buttons). The app removes
    ///     the item; the bar animates its collapse.
    ///   - onTogglePin: the pin was clicked (nil: no pin buttons).
    ///   - icon: the glyph before each title (a file's icon).
    public init(_ items: [DocumentTabItem<ID>], selection: Binding<ID?>, style: DocumentTabBarStyle = .editor,
                onClose: (@MainActor (ID) -> Void)? = nil, onTogglePin: (@MainActor (ID) -> Void)? = nil,
                @ViewBuilder icon: @escaping (DocumentTabItem<ID>) -> Icon) {
        self.items = items
        self.selection = selection
        self.style = style
        self.onClose = onClose
        self.onTogglePin = onTogglePin
        self.icon = icon
    }

    @Environment(\.colorScheme) private var scheme

    public var body: some View {
        let style = style
        let selected = items.firstIndex { $0.id == selection.wrappedValue }
        TabRowLayout(style: style, selected: selected) {
            // The selected capsule: one view, placed on the selected tab, so
            // a new selection slides it there.
            TabCapsule(style: style).fill(style.selectedFill.resolve(scheme))
                .opacity(selected == nil ? 0 : 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            ForEach(items) { item in
                DocumentTab(item: item, isSelected: item.id == selection.wrappedValue, style: style, scheme: scheme,
                          select: { selection.wrappedValue = item.id },
                          close: onClose.map { c in { c(item.id) } },
                          togglePin: style.showsPin ? onTogglePin.map { p in { p(item.id) } } : nil,
                          icon: AnyView(icon(item)), pinGlyph: pinGlyph)
                    .transition(.modifier(active: TabCollapse(fraction: 0), identity: TabCollapse(fraction: 1)))
            }
        }
        .animation(.easeOut(duration: style.closeDuration).delay(style.closeDelay), value: items.map(\.id))
        .animation(.easeInOut(duration: style.selectionDuration), value: selected)
        .frame(height: style.barHeight)
        .frame(maxWidth: .infinity)
        .background(style.trackFill.resolve(scheme))
        .accessibilityAttributes { a in
            a.role = .tabList
            a.children = .contain
        }
    }
}

extension DocumentTabBar where Icon == EmptyView {
    public init(_ items: [DocumentTabItem<ID>], selection: Binding<ID?>, style: DocumentTabBarStyle = .editor,
                onClose: ((ID) -> Void)? = nil, onTogglePin: ((ID) -> Void)? = nil) {
        self.init(items, selection: selection, style: style, onClose: onClose, onTogglePin: onTogglePin) { _ in EmptyView() }
    }
}

/// A tab's share of the bar (1; a closing tab shrinks to 0).
struct TabWeightKey: LayoutValueKey {
    static let defaultValue: CGFloat = 1
}

/// A closing tab's collapse.
nonisolated struct TabCollapse: Animatable {
    var fraction: CGFloat
    var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }
}

extension TabCollapse: ViewModifier {
    @MainActor func body(content: Content) -> some View {
        content.layoutValue(key: TabWeightKey.self, value: max(0, min(1, fraction))).clipped()
    }
}

/// The capsule shape of a tab.
struct TabCapsule: Shape {
    let style: DocumentTabBarStyle
    func path(in r: CGRect) -> Path {
        let k = min(style.cornerRadius ?? r.height / 2, r.height / 2, r.width / 2)
        return Path(roundedRect: r, cornerRadius: max(0, k))
    }
}

/// Places the selected capsule (subview 0) and the tabs: the tabs share the
/// width by weight, inset by the track's inset, centred vertically.
struct TabRowLayout: Layout {
    let style: DocumentTabBarStyle
    let selected: Int?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 200, height: style.barHeight)
    }

    func frames(in bounds: CGRect, subviews: Subviews) -> [CGRect] {
        let tabs = subviews.dropFirst()
        let weights = tabs.map { $0[TabWeightKey.self] }
        let total = weights.reduce(0, +)
        let gaps = CGFloat(max(0, weights.filter { $0 > 0.001 }.count - 1)) * style.tabSpacing
        let avail = max(0, bounds.width - 2 * style.trackInset - gaps)
        var x = bounds.minX + style.trackInset
        let y = bounds.minY + ((bounds.height - style.tabHeight) / 2).rounded()
        var out: [CGRect] = []
        for w in weights {
            let width = total > 0 ? avail * w / total : 0
            out.append(CGRect(x: x, y: y, width: width, height: style.tabHeight))
            x += width + (w > 0.001 ? style.tabSpacing * min(1, w) : 0)
        }
        return out
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let f = frames(in: bounds, subviews: subviews)
        for (i, r) in f.enumerated() {
            subviews[i + 1].place(at: r.origin, anchor: .topLeading, proposal: ProposedViewSize(r.size))
        }
        let capsule = selected.flatMap { f.indices.contains($0) ? f[$0] : nil } ?? CGRect(x: bounds.minX, y: bounds.minY, width: 0, height: 0)
        subviews[0].place(at: capsule.origin, anchor: .topLeading, proposal: ProposedViewSize(capsule.size))
    }
}

/// One tab: its × (leading), icon and title (centred), pin (trailing).
struct DocumentTab<ID: Hashable>: View {
    let item: DocumentTabItem<ID>
    let isSelected: Bool
    let style: DocumentTabBarStyle
    let scheme: ColorScheme
    let select: @MainActor () -> Void
    let close: (@MainActor () -> Void)?
    let togglePin: (@MainActor () -> Void)?
    let icon: AnyView
    var pinGlyph: (@MainActor (Bool) -> AnyView)?
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        let showsControls = hovering || isSelected
        let label = (isSelected ? style.selectedLabel : style.label).resolve(scheme)
        ZStack {
            if let fill = style.tabFill, !isSelected {
                TabCapsule(style: style).fill(fill.resolve(scheme))
            }
            HStack(spacing: 4) {
                icon
                Text(verbatim: item.title)
                    .font(.system(size: style.fontSize))
                    .foregroundStyle(label)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .padding(.horizontal, style.closeButtonSize + 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in
                guard !pressed else { return }
                pressed = true
                select()
            }.onEnded { _ in pressed = false })
            HStack(spacing: 0) {
                if let close {
                    TabCloseButton(style: style, isSelected: isSelected, scheme: scheme, action: close)
                        .opacity(showsControls ? 1 : 0)
                        .allowsHitTesting(showsControls)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                if let togglePin {
                    Button(action: togglePin) {
                        pin(item.isPinned, label)
                            .frame(width: style.closeButtonSize, height: style.closeButtonSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .opacity(showsControls || item.isPinned ? 1 : 0)
                    .allowsHitTesting(showsControls || item.isPinned)
                    .accessibilityHidden(true)
                } else if item.isPinned {
                    pin(true, label).frame(width: style.closeButtonSize)
                }
            }
            .padding(.horizontal, 3)
        }
        .onHover { hovering = $0 }
        .modifier(TabHelp(item: item, delay: style.tooltipDelay))
        .accessibilityAttributes { a in
            a.role = .tab
            a.children = .ignore
            a.label = item.title
            if isSelected { a.addTraits = .isSelected }
            a.actions["default"] = select
            if let close { a.actions["close"] = close }
            if let togglePin { a.actions[item.isPinned ? "unpin" : "pin"] = togglePin }
        }
    }
}

extension DocumentTab {
    @ViewBuilder
    func pin(_ pinned: Bool, _ ink: Color) -> some View {
        if let pinGlyph {
            pinGlyph(pinned).foregroundStyle(ink)
        } else {
            TabPinGlyph(filled: pinned).fill(ink, style: FillStyle(eoFill: true)).frame(width: 9, height: 11)
        }
    }
}

/// The tab's tooltip: the title in bold over the detail line.
struct TabHelp<ID: Hashable>: ViewModifier {
    let item: DocumentTabItem<ID>
    let delay: TimeInterval
    func body(content: Content) -> some View {
        if let title = item.helpTitle {
            let text = item.helpDetail.map { Text(verbatim: title).bold() + Text(verbatim: "\n" + $0) } ?? Text(verbatim: title).bold()
            content.help(text, delay: delay)
        } else {
            content
        }
    }
}

/// The × of a tab, with its hover and held bezel.
struct TabCloseButton: View {
    let style: DocumentTabBarStyle
    let isSelected: Bool
    let scheme: ColorScheme
    let action: @MainActor () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) { EmptyView() }
            .buttonStyle(TabCloseStyle(style: style, isSelected: isSelected, scheme: scheme, hovering: hovering))
            .frame(width: style.closeButtonSize, height: style.closeButtonSize)
            .onHover { hovering = $0 }
    }
}

struct TabCloseStyle: ButtonStyle {
    let style: DocumentTabBarStyle
    let isSelected: Bool
    let scheme: ColorScheme
    let hovering: Bool

    func makeBody(configuration: Configuration) -> some View {
        let bezel = configuration.isPressed ? style.closeBezelHeld : (isSelected ? style.selectedCloseBezel : style.closeBezel)
        let ink = (isSelected ? style.selectedLabel : style.label).resolve(scheme)
        ZStack {
            Circle().fill(bezel.resolve(scheme))
                .frame(width: style.closeBezelSize, height: style.closeBezelSize)
                .opacity(hovering || configuration.isPressed ? 1 : 0)
                // In at once; out over ≈ 150 ms.
                .animation(hovering ? nil : .easeOut(duration: style.closeBezelFade), value: hovering)
            TabCloseGlyph().stroke(ink, style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
                .frame(width: 7, height: 7)
        }
        .frame(width: style.closeButtonSize, height: style.closeButtonSize)
        .contentShape(Rectangle())
    }
}

/// The × (our own drawing).
struct TabCloseGlyph: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.move(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        return p
    }
}

/// A pushpin (our own drawing): a head, a collar and a needle.
struct TabPinGlyph: Shape {
    let filled: Bool
    func path(in r: CGRect) -> Path {
        let w = r.width, h = r.height
        var p = Path()
        // Head.
        p.addRoundedRect(in: CGRect(x: r.minX + w * 0.2, y: r.minY, width: w * 0.6, height: h * 0.45), cornerSize: CGSize(width: w * 0.12, height: w * 0.12))
        // Collar.
        p.addRect(CGRect(x: r.minX, y: r.minY + h * 0.45, width: w, height: h * 0.12))
        // Needle.
        p.addRect(CGRect(x: r.midX - 0.6, y: r.minY + h * 0.57, width: 1.2, height: h * 0.43))
        if !filled {
            // Outline only: the head's inside knocked out.
            p.addRect(CGRect(x: r.minX + w * 0.32, y: r.minY + h * 0.08, width: w * 0.36, height: h * 0.3))
        }
        return p
    }
}
