import Foundation
import OVPlatform
#if OPENVIEWS_RENAMED
import OpenViewsCore
#else
import SwiftUICore
#endif

// Menus (round R8): `Menu` and the pop-up menu window that `Menu` and menu
// `Picker`s open. The pop-up is a window of its own, created through
// OVPlatform as a pop-up menu of the presenting window (SDL3 pop-up windows on
// X11 and Wayland; the headless back end keeps it in memory); when the window
// system refuses one, the content is shown as an overlay inside the window
// (AppHost.swift). Inside a pop-up, buttons and toggles are menu items, a
// nested `Menu` opens a submenu at its row's trailing edge — on a click, on
// Right, or when the pointer rests on its row for 0.2 s (P-212, as the
// macOS IDE's menus: measured ≈ 0.2 s) — and choosing an item closes the
// whole chain. Resting on another row of the menu closes its open submenu.
// Escape closes the pop-up, the arrow keys move between items, Space and
// Return choose; a press outside closes it. The rows that open a submenu
// stay highlighted while it is open.
//
// Look (Ycode, 09 §4.2): a rectangle in the menu background colour with a
// hairline outline, 5 points above and below the rows; rows 26 points high
// with an 18-point slot for check marks.

// MARK: - Dismissal

private enum PopupDismissKey: EnvironmentKey { static let defaultValue: (@MainActor () -> Void)? = nil }

extension EnvironmentValues {
    /// Closes the pop-up chain the view is in (menu items call it).
    package var _dismissPopup: (@MainActor () -> Void)? {
        get { self[PopupDismissKey.self] }
        set { self[PopupDismissKey.self] = newValue }
    }
}

/// A weak reference to the view node a modifier sits on (to read its window
/// frame when a control opens a pop-up).
final class NodeRef {
    weak var node: ViewNode?
    @MainActor var windowFrame: CGRect? { node.flatMap { HitTesting.frame(of: $0, mirrorWidth: nil) } }
}

struct NodeCaptureModifier: PrimitiveModifier {
    let ref: NodeRef
    func _inserted(node: ViewNode) { ref.node = node }
    func _updated(old: NodeCaptureModifier, node: ViewNode) { ref.node = node }
}

/// Holds the pop-up a control opened.
@MainActor
final class PopupBox {
    var handle: PopupHandle?
    var isOpen: Bool { handle.map { !$0.isDismissed } ?? false }
}

/// Opens `content` as a pop-up below (or, for submenus, beside) the view of
/// `ref`.
@MainActor
func openPopup(services: WindowServices?, ref: NodeRef, box: PopupBox, submenu: Bool, minWidth: CGFloat? = nil,
               over selected: Int? = nil, textInset: CGFloat = 0, offset: CGFloat? = nil,
               onDismiss: @escaping () -> Void = {}, content: AnyView) {
    guard let services, let popups = services.popups, let frame = ref.windowFrame else { return }
    if box.isOpen {
        box.handle?.dismiss()
        return
    }
    if !submenu, let selected {
        // P-217 (L-222): a pop-up button's menu opens over the button with
        // its selected row on the button and that row's title on the
        // button's (macOS pop-up buttons); near the screen's edges it is
        // moved, not flipped.
        let placed = MenuMetrics.overSelection(frame, selected: selected, textInset: textInset)
        box.handle = popups.presentPopup(content: content, origin: placed.origin, anchor: nil,
                                         minWidth: max(minWidth ?? 0, placed.minWidth), chrome: .menu, fallbackKeys: nil,
                                         onDismiss: onDismiss)
        return
    }
    let origin = submenu ? CGPoint(x: frame.maxX - 2, y: frame.minY - MenuMetrics.verticalPadding)
                         : CGPoint(x: frame.minX, y: frame.maxY + (offset ?? 4))
    box.handle = popups.presentPopup(content: content, origin: origin, anchor: frame, minWidth: minWidth ?? (submenu ? 0 : frame.width),
                                     chrome: .menu, fallbackKeys: nil, onDismiss: onDismiss)
}

enum MenuMetrics {
    static let verticalPadding: CGFloat = 5
    static let rowHeight: CGFloat = 26
    static let checkSlot: CGFloat = 18
    static let horizontalPadding: CGFloat = 10
    /// How long the pointer rests on a row before its submenu opens (or a
    /// sibling's open submenu closes); P-212.
    static let submenuDelay: TimeInterval = 0.2
    /// Where a row's title starts in the menu (the row's padding and the
    /// check mark's slot).
    static let titleInset: CGFloat = horizontalPadding - 4 + checkSlot

    /// P-217: the origin and least width of a pop-up button's menu that
    /// puts row `selected` (of plain rows) on the button `frame`, centred on
    /// it, its title over the button's title (`textInset` into the button).
    static func overSelection(_ frame: CGRect, selected: Int, textInset: CGFloat) -> (origin: CGPoint, minWidth: CGFloat) {
        let rowTop = verticalPadding + CGFloat(max(0, selected)) * rowHeight
        let origin = CGPoint(x: (frame.minX + textInset - titleInset).rounded(), y: (frame.midY - rowTop - rowHeight / 2).rounded())
        return (origin, frame.maxX - origin.x)
    }
}

/// The rest timer of a menu row (P-212).
@MainActor
final class MenuRowRest {
    weak var services: WindowServices?

    func start(_ services: WindowServices?, fire: @escaping @MainActor () -> Void) {
        guard let services else { return }
        self.services = services
        services.setTimer(self, at: services.lastEventTime + MenuMetrics.submenuDelay) { _ in
            MainActor.assumeIsolated { fire() }
        }
    }

    func cancel() { services?.setTimer(self, at: nil) { _ in } }
}

/// The frame of a pop-up menu around its rows.
struct MenuChrome<Content: View>: View {
    let content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let palette = ControlPalette(scheme)
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.vertical, MenuMetrics.verticalPadding)
        .frame(minWidth: 120, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.menuBackground)
        .overlay { Rectangle().strokeBorder(palette.outline, lineWidth: 1).allowsHitTesting(false) }
        .environment(\._inMenu, true)
        .buttonStyle(MenuItemButtonStyle())
    }
}

// MARK: - Menu items

/// The primitive style buttons get inside a pop-up.
struct MenuItemButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View { MenuItemButton(configuration: configuration) }
}

/// One row of a menu.
struct MenuRow<Label: View>: View {
    let label: Label
    let checked: Bool
    let trailing: AnyView?
    let isDestructive: Bool
    let action: @MainActor () -> Void
    /// Choosing the row closes the pop-up (false for submenu rows).
    var closes = true
    /// A submenu row: what the pointer resting on it does (opens the
    /// submenu), and whether its submenu is open (the row stays
    /// highlighted). Other rows close the menu's open submenu on a rest.
    var onRest: (@MainActor () -> Void)?
    var isExpanded = false
    @Environment(\._dismissPopup) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\._windowServices) private var services
    @State private var hovered = false
    @State private var isFocused = false
    @State private var isPressed = false
    @State private var rest = MenuRowRest()

    var body: some View {
        let palette = ControlPalette(scheme)
        let highlighted = (hovered || isFocused || isPressed || isExpanded) && isEnabled
        let run: @MainActor () -> Void = { [dismiss, closes, action] in
            if closes { dismiss?() }
            action()
        }
        HStack(spacing: 0) {
            ZStack {
                if checked { Image(systemName: "checkmark").imageScale(.small) }
            }
            .frame(width: MenuMetrics.checkSlot)
            label
            Spacer(minLength: 16)
            if let trailing { trailing.foregroundStyle(.secondary) }
        }
        .foregroundStyle(isDestructive ? AnyShapeStyle(Color.red) : AnyShapeStyle(Color.primary))
        .opacity(isEnabled ? 1 : 0.4)
        .padding(.horizontal, MenuMetrics.horizontalPadding - 4)
        .frame(maxWidth: .infinity, minHeight: MenuMetrics.rowHeight, alignment: .leading)
        .background {
            if highlighted { RoundedRectangle(cornerRadius: 4).fill(palette.menuHighlight).padding(.horizontal, 4) }
        }
        .contentShape(Rectangle())
        .onHover { h in
            hovered = h
            hoverChanged(h)
        }
        .gesture(ControlPressGesture(onPressed: { p in isPressed = p }, onAction: { run() }))
        .controlFocus($isFocused) { k in
            guard isActivationKey(k) || (k.isDown && k.key == .rightArrow && !closes) else { return false }
            run()
            return true
        }
    }
}

extension MenuRow {
    /// P-212: the pointer resting on the row opens its submenu, or closes
    /// the submenu another row of this menu opened.
    private func hoverChanged(_ inside: Bool) {
        guard inside else {
            rest.cancel()
            return
        }
        let services = services, onRest = onRest, enabled = isEnabled
        rest.start(services) {
            if let onRest {
                if enabled { onRest() }
            } else {
                services?.popups?.dismissChildPopups()
            }
        }
    }
}

struct MenuItemButton: View {
    let configuration: PrimitiveButtonStyleConfiguration
    /// The item's keyboard shortcut, shown at the trailing end (R11).
    @Environment(\._keyboardShortcut) private var shortcut
    var body: some View {
        let c = configuration
        MenuRow(label: c.label, checked: false,
                trailing: shortcut.map { AnyView(Text($0.displayText).font(.footnote)) },
                isDestructive: c.role == .destructive,
                action: { c.trigger() })
    }
}

struct MenuItemToggle: View {
    let configuration: ToggleStyleConfiguration
    var body: some View {
        let isOn = configuration.$isOn
        MenuRow(label: configuration.label, checked: isOn.wrappedValue, trailing: nil, isDestructive: false,
                action: { isOn.wrappedValue.toggle() })
    }
}

// MARK: - Menu

/// A control that shows a pop-up menu of actions.
public struct Menu<Label: View, Content: View>: View {
    let label: Label
    let content: Content
    let primaryAction: (@MainActor () -> Void)?
    @Environment(\._menuStyle) private var style
    @Environment(\._inMenu) private var inMenu
    @Environment(\._windowServices) private var services
    @Environment(\._inCommandHost) private var inCommandHost
    @Environment(\._desktopChrome) private var desktop
    @Environment(\._menuOffset) private var menuOffset
    @Environment(\._menuTrigger) private var trigger
    /// The button style around the menu (`.menuStyle(.button)` draws its
    /// button with it, as SwiftUI's `ButtonMenuStyle` does).
    @Environment(\._buttonStyle) private var ambientButtonStyle
    @State private var ref = NodeRef()
    @State private var box = PopupBox()
    /// A submenu row's submenu is open (P-212: its row stays highlighted).
    @State private var isExpanded = false

    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label) {
        self.content = content()
        self.label = label()
        primaryAction = nil
    }

    public init(@ViewBuilder content: () -> Content, @ViewBuilder label: () -> Label,
                primaryAction: @escaping @MainActor () -> Void) {
        self.content = content()
        self.label = label()
        self.primaryAction = primaryAction
    }

    public var body: some View {
        if inCommandHost {
            // R13: in the window's commands host (never laid out) the items
            // are built too, so the keyboard shortcuts of a submenu's items
            // work before the menu has been opened, as in a desktop menu bar.
            control
            content.environment(\._inMenu, true)
        } else {
            control
        }
    }

    @ViewBuilder
    private var control: some View {
        let services = services, ref = ref, box = box
        // A trigger reaches this menu only, not the menus inside it.
        let popup = AnyView(content.environment(\._menuTrigger, nil))
        let expanded = $isExpanded
        // P-217 (L-222): on a desktop, a menu that is a picker's choices
        // (a pop-up button built as a menu) opens over its chosen row.
        let overChoice = desktop && !inMenu
        let offset = menuOffset
        let open: @MainActor () -> Void = {
            openPopup(services: services, ref: ref, box: box, submenu: inMenu,
                      over: overChoice ? pickerChoice(popup) : nil, offset: offset,
                      onDismiss: { if expanded.wrappedValue { expanded.wrappedValue = false } }, content: popup)
            if box.isOpen && inMenu { expanded.wrappedValue = true }
        }
        // B6-OPENVIEWS round 2: `menuTrigger(_:)` opens it from code.
        // swiftlint:disable:next redundant_discardable_let - a statement inside a view builder must be a declaration
        let _ = trigger?.connect(open: { if !box.isOpen { open() } }, close: { box.handle?.dismiss() }, isOpen: { box.isOpen })
        if inMenu {
            MenuRow(label: label, checked: false, trailing: AnyView(Image(systemName: "chevron.right").imageScale(.small)),
                    isDestructive: false, action: open, closes: false,
                    onRest: { if !box.isOpen { open() } }, isExpanded: isExpanded)
                .modifier(NodeCaptureModifier(ref: ref))
        } else {
            let action = primaryAction ?? open
            Group {
                // `.menuStyle(.button)` under a `.buttonStyle(…)`: the
                // menu's button takes that style (its hover, press and
                // grow), as in SwiftUI; otherwise the menu style's look.
                if style == 1, ambientButtonStyle != nil {
                    Button(action: action) { label }
                } else {
                    Button(action: action) { label }
                        .buttonStyle(style == 1 ? AnyPrimitiveStyleBox.bordered : AnyPrimitiveStyleBox.borderless)
                }
            }
            // B5-STATES: a desktop menu opens on mouse-down (ControlStates.swift).
            .environment(\._controlPressTrigger, DesktopControlStates.menuTrigger(desktop: desktop, hasPrimaryAction: primaryAction != nil))
            .modifier(NodeCaptureModifier(ref: ref))
        }
    }
}

private enum MenuOffsetKey: EnvironmentKey { static let defaultValue: CGFloat? = nil }
private enum MenuTriggerKey: EnvironmentKey { static let defaultValue: MenuTrigger? = nil }

/// Opens a `Menu` from code (B6-OPENVIEWS round 2, for B6-TABS: ⌃1–⌃6 open
/// the jump bar's menus on Linux). OpenViews API, not SwiftUI's. Keep one
/// per menu (in `@State` or a model) and attach it with `menuTrigger(_:)`;
/// `open()` opens the menu as a click on its button does (below the
/// button, the keyboard in the menu), once the menu has been laid out.
@MainActor
public final class MenuTrigger {
    private var openAction: (@MainActor () -> Void)?
    private var closeAction: (@MainActor () -> Void)?
    private var isOpenProbe: (@MainActor () -> Bool)?

    public init() {}

    /// Opens the menu (nothing when it is open or not shown).
    public func open() { openAction?() }
    public func close() { closeAction?() }
    public var isOpen: Bool { isOpenProbe?() ?? false }
    /// The menu is in a window (its button has been built).
    public var isConnected: Bool { openAction != nil }

    func connect(open: @escaping @MainActor () -> Void, close: @escaping @MainActor () -> Void, isOpen: @escaping @MainActor () -> Bool) {
        openAction = open
        closeAction = close
        isOpenProbe = isOpen
    }
}

extension EnvironmentValues {
    package var _menuOffset: CGFloat? {
        get { self[MenuOffsetKey.self] }
        set { self[MenuOffsetKey.self] = newValue }
    }

    var _menuTrigger: MenuTrigger? {
        get { self[MenuTriggerKey.self] }
        set { self[MenuTriggerKey.self] = newValue }
    }
}

extension View {
    /// OpenViews (not SwiftUI API; asked by B5-NEWPROJECT): the gap between
    /// a `Menu`'s button and its menu when it opens below it (4 by default).
    public func _menuOffset(_ gap: CGFloat) -> some View { environment(\._menuOffset, gap) }

    /// OpenViews (not SwiftUI API): lets `trigger` open the `Menu` this
    /// modifier is on (or the one inside it).
    public func menuTrigger(_ trigger: MenuTrigger) -> some View { environment(\._menuTrigger, trigger) }
}

/// P-217: the chosen row of a menu whose content is a picker's choices
/// alone (nil for other menus): the content is built once, unlaid out.
@MainActor
func pickerChoice(_ content: AnyView) -> Int? {
    let g = ViewGraph(rootView: content.environment(\._inMenu, true))
    g.update()
    defer {
        g.setRootView(EmptyView())
        g.update()
    }
    var pickers: [Int?] = []
    var rows = 0
    g.root?.forEachNode { n in
        if let p = n.view as? InlinePicker { pickers.append(p.selected) }
        if n.view is MenuItemButton { rows += 1 }
    }
    guard pickers.count == 1, rows == 0, let selected = pickers[0] else { return nil }
    return selected
}

/// A style chosen by value (the menu styles map onto button looks).
enum AnyPrimitiveStyleBox: PrimitiveButtonStyle {
    case bordered, borderless
    func makeBody(configuration: Configuration) -> some View {
        switch self {
        case .bordered: BorderedButtonBody(configuration: configuration, kind: .bordered)
        case .borderless: BorderlessButtonStyle().makeBody(configuration: configuration)
        }
    }
}

extension Menu where Label == Text {
    public init(_ titleKey: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(content: content) { Text(titleKey) }
    }

    @_disfavoredOverload
    public init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
        self.init(content: content) { Text(title) }
    }
}

extension Menu where Label == _TitleAndIconLabel {
    public init(_ titleKey: LocalizedStringKey, systemImage: String, @ViewBuilder content: () -> Content) {
        self.init(content: content) { _TitleAndIconLabel(titleKey, systemImage: systemImage) }
    }
}

// MARK: - Menu styles

/// What a menu style draws.
public struct MenuStyleConfiguration {
    public struct Label: View {
        let content: AnyView
        public var body: AnyView { content }
    }

    public struct Content: View {
        let content: AnyView
        public var body: AnyView { content }
    }
}

@MainActor @preconcurrency
public protocol MenuStyle {
    /// Ycode's style identifier: 0 borderless (automatic), 1 button.
    var _ovStyleKind: Int { get }
}

public struct DefaultMenuStyle: MenuStyle {
    public init() {}
    public var _ovStyleKind: Int { 0 }
}

public struct ButtonMenuStyle: MenuStyle {
    public init() {}
    public var _ovStyleKind: Int { 1 }
}

public struct BorderlessButtonMenuStyle: MenuStyle {
    public init() {}
    /// 2: borderless, asked for (a desktop pop-up picker draws the macOS
    /// IDE's inspector pop-up; menus draw as 0).
    public var _ovStyleKind: Int { 2 }
}

extension MenuStyle where Self == DefaultMenuStyle {
    public static var automatic: DefaultMenuStyle { DefaultMenuStyle() }
}

extension MenuStyle where Self == ButtonMenuStyle {
    public static var button: ButtonMenuStyle { ButtonMenuStyle() }
}

extension MenuStyle where Self == BorderlessButtonMenuStyle {
    public static var borderlessButton: BorderlessButtonMenuStyle { BorderlessButtonMenuStyle() }
}

private enum MenuStyleKey: EnvironmentKey { static let defaultValue = 0 }

extension EnvironmentValues {
    var _menuStyle: Int {
        get { self[MenuStyleKey.self] }
        set { self[MenuStyleKey.self] = newValue }
    }
}

extension View {
    public func menuStyle<S: MenuStyle>(_ style: S) -> some View { environment(\._menuStyle, style._ovStyleKind) }
}
