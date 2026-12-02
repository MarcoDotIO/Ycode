import Foundation
import Observation
import OVPlatform
#if OPENVIEWS_RENAMED
import OpenViewsCore
#else
import SwiftUICore
#endif

// The menu bar (round R11). Linux desktops have no global menu bar, so every
// main window draws its own, in the window, above the toolbar (Ycode's
// choice; exporting through the D-Bus menu protocol is left for later).
//
// Menus, in order: the application menu (titled with the app's name), File,
// Edit, View, the app's `CommandMenu`s (after View, as the public
// documentation places them), Window, Help. Each standard menu is a list of
// standard groups (`CommandGroupPlacement`); a group shows its default items,
// or a `CommandGroup(replacing:)`'s items, with `CommandGroup(before:)` and
// `(after:)` items around them; non-empty groups are separated by a
// separator. Menus with no items are not shown.
//
// Default items (Ycode's; ⌘ is pressed as Ctrl on Linux): About <App>;
// Settings… (⌘, — when the app has a `Settings` scene); Quit <App> (⌘Q); New
// Window (⌘N — when the app has a `WindowGroup`); Close Window (⌘W); Undo
// (⌘Z), Redo (⇧⌘Z), Cut (⌘X), Copy (⌘C), Paste (⌘V), Select All (⌘A) —
// acting on the focused text view; Show/Hide Toolbar (when the window has a
// toolbar), Show/Hide Sidebar (⌥⌘S, with `SidebarCommands`); Minimize (⌘M),
// the open windows, the app's single `Window` scenes; <App> Help (disabled:
// no help book).
//
// Interaction: a press on a title opens its menu (a pop-up window, R8); while
// a menu is open, moving the pointer over another title opens that one; Left
// and Right move between menus, Up and Down between items, Escape closes; F10
// opens the first menu. Items run on release, as in R8's menus.

// MARK: - What the host offers the standard items

/// Actions of the application host for the standard menu items of one window.
@MainActor
package final class AppCommandActions {
    package typealias Action = @MainActor @Sendable () -> Void
    package var appName = "OpenViews"
    package var quit: Action = {}
    package var newWindow: Action?
    package var closeWindow: Action = {}
    package var openSettings: Action?
    package var minimize: Action = {}
    package var about: Action = {}
    /// Open main windows: title, whether it is this window, activation.
    package var windows: @MainActor () -> [(title: String, isCurrent: Bool, activate: Action)] = { [] }
    /// The app's single-window scenes (`Window`): title and opener.
    package var singleWindows: [(title: String, open: Action)] = []
    package init() {}
}

private enum AppCommandsKey: EnvironmentKey { static let defaultValue: AppCommandActions? = nil }
private enum PopupOwnerServicesKey: EnvironmentKey { static let defaultValue: WindowServices? = nil }

extension EnvironmentValues {
    package var _appCommands: AppCommandActions? {
        get { self[AppCommandsKey.self] }
        set { self[AppCommandsKey.self] = newValue }
    }

    /// In a pop-up: the services of the window that presented it (Edit menu
    /// items act on that window's focused text view).
    package var _popupOwnerServices: WindowServices? {
        get { self[PopupOwnerServicesKey.self] }
        set { self[PopupOwnerServicesKey.self] = newValue }
    }
}

// MARK: - Shortcut text

extension KeyboardShortcut {
    /// The shortcut as a menu shows it, as the macOS IDE's menus do
    /// (P-212, L-006): the modifier glyphs in the order ⌃ ⌥ ⇧ ⌘, then the
    /// key ("⇧⌘Z", "⌃⌘F", "⌥⌘←", "⌘↩"). On Linux ⌘ is pressed as Ctrl (or
    /// Super) and ⌃ as Ctrl (09-open-design.md §4.1); the menus still name
    /// them apart, so ⌘1 and ⌃1 read differently.
    package var displayText: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + Self.keyGlyph(key)
    }

    /// The key's glyph in a menu: arrows, Return, Escape, Delete and the
    /// like as symbols, function keys as "F5", letters in upper case.
    static func keyGlyph(_ key: KeyEquivalent) -> String {
        switch key {
        case .return: return "↩"
        case .escape: return "⎋"
        case .delete: return "⌫"
        case .deleteForward: return "⌦"
        case .tab: return "⇥"
        case .space: return "Space"
        case .upArrow: return "↑"
        case .downArrow: return "↓"
        case .leftArrow: return "←"
        case .rightArrow: return "→"
        case .home: return "↖"
        case .end: return "↘"
        case .pageUp: return "⇞"
        case .pageDown: return "⇟"
        case .clear: return "⌧"
        default:
            if let v = key.character.unicodeScalars.first?.value, key.character.unicodeScalars.count == 1, (0xF704...0xF726).contains(v) {
                return "F\(v - 0xF703)"
            }
            return String(key.character).uppercased()
        }
    }
}

// MARK: - Standard items

/// Edit actions on the focused text view (R8's editing core).
package enum StandardEditCommand: String, CaseIterable, Sendable {
    case undo, redo, cut, copy, paste, delete, selectAll

    var title: String {
        switch self {
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .cut: return "Cut"
        case .copy: return "Copy"
        case .paste: return "Paste"
        case .delete: return "Delete"
        case .selectAll: return "Select All"
        }
    }

    var shortcut: KeyboardShortcut? {
        switch self {
        case .undo: return KeyboardShortcut("z")
        case .redo: return KeyboardShortcut("z", modifiers: [.command, .shift])
        case .cut: return KeyboardShortcut("x")
        case .copy: return KeyboardShortcut("c")
        case .paste: return KeyboardShortcut("v")
        case .delete: return nil
        case .selectAll: return KeyboardShortcut("a")
        }
    }
}

/// An Edit menu item: enabled when the focused text view can perform it. In
/// the commands host it draws nothing (text views take these keys
/// themselves, R8).
struct EditCommandItem: View {
    let command: StandardEditCommand
    @Environment(\._inCommandHost) private var hidden
    @Environment(\._windowServices) private var services
    @Environment(\._popupOwnerServices) private var ownerServices

    var body: some View {
        if !hidden {
            let target = ownerServices ?? services
            let client = target?.focus.focusedClient
            let enabled = client?.canPerform(command, clipboard: target?.clipboard) ?? false
            // B6-OPENVIEWS round 2: Undo and Redo name the action (P-061's
            // "Undo Typing"); the focused client gives the title.
            let custom = command == .undo || command == .redo ? client?.menuTitle(for: command) : nil
            Button(custom ?? command.title) { target?.focus.focusedClient?.perform(command, clipboard: target?.clipboard) }
                .keyboardShortcut(command.shortcut)
                .disabled(!enabled)
        }
    }
}

/// A standard item that runs a host action.
struct StandardItem: View {
    let title: String
    let shortcut: KeyboardShortcut?
    var enabled = true
    let action: AppCommandActions.Action

    var body: some View {
        Button(title, action: action)
            .keyboardShortcut(shortcut)
            .disabled(!enabled)
    }
}

/// Show/Hide Toolbar.
struct ToolbarToggleItem: View {
    @Environment(\._windowServices) private var services
    @Environment(\._popupOwnerServices) private var ownerServices
    var body: some View {
        let target = ownerServices ?? services
        if let toolbar = target?.toolbar, toolbar.hasItems {
            Button(toolbar.isVisible ? "Hide Toolbar" : "Show Toolbar") { toolbar.isVisible.toggle() }
                .keyboardShortcut("t", modifiers: [.command, .option])
        }
    }
}

/// Show/Hide Sidebar (with `SidebarCommands`).
struct SidebarToggleItem: View {
    @Environment(\._windowServices) private var services
    @Environment(\._popupOwnerServices) private var ownerServices
    var body: some View {
        let target = ownerServices ?? services
        let sidebar = target?.sidebar
        Button(sidebar?.isVisible == false ? "Show Sidebar" : "Hide Sidebar") { sidebar?.toggle() }
            .keyboardShortcut("s", modifiers: [.command, .option])
            .disabled(sidebar == nil)
    }
}

/// The open windows (Window menu).
struct WindowListItems: View {
    let actions: AppCommandActions
    @Environment(\._inCommandHost) private var hidden
    var body: some View {
        if !hidden {
            let list = actions.windows()
            ForEach(Array(list.enumerated()), id: \.offset) { pair in
                let w = pair.element
                Toggle(w.title.isEmpty ? "Window \(pair.offset + 1)" : w.title,
                       isOn: Binding(get: { w.isCurrent }, set: { _ in w.activate() }))
            }
        }
    }
}

// MARK: - Assembly

/// One menu of the bar.
package struct MenuBarMenu {
    package let title: String
    package let sections: [AnyView]
}

@MainActor
enum MenuAssembly {
    struct Placed {
        var before: [AnyView] = []
        var replacing: [AnyView]?
        var after: [AnyView] = []
    }

    /// The standard menus and their groups.
    static func standardMenus(appName: String) -> [(title: String, groups: [CommandGroupPlacement])] {
        [
            (appName, [.appInfo, .appSettings, .systemServices, .appVisibility, .appTermination]),
            ("File", [.newItem, .saveItem, .importExport, .printItem]),
            ("Edit", [.undoRedo, .pasteboard, .textEditing, .textFormatting]),
            ("View", [.toolbar, .sidebar]),
            ("Window", [.windowSize, .windowArrangement, .windowList, .singleWindowList]),
            ("Help", [.help]),
        ]
    }

    /// The default items of a group.
    static func defaults(_ g: CommandGroupPlacement, actions: AppCommandActions, standard: Set<String>) -> [AnyView] {
        switch g {
        case .appInfo:
            return [AnyView(StandardItem(title: "About \(actions.appName)", shortcut: nil, action: actions.about))]
        case .appSettings:
            guard let open = actions.openSettings else { return [] }
            return [AnyView(StandardItem(title: "Settings…", shortcut: KeyboardShortcut(","), action: open))]
        case .appTermination:
            return [AnyView(StandardItem(title: "Quit \(actions.appName)", shortcut: KeyboardShortcut("q"), action: actions.quit))]
        case .newItem:
            var items: [AnyView] = []
            if let n = actions.newWindow {
                items.append(AnyView(StandardItem(title: "New Window", shortcut: KeyboardShortcut("n"), action: n)))
            }
            items.append(AnyView(StandardItem(title: "Close Window", shortcut: KeyboardShortcut("w"), action: actions.closeWindow)))
            return items
        case .undoRedo:
            return [AnyView(EditCommandItem(command: .undo)), AnyView(EditCommandItem(command: .redo))]
        case .pasteboard:
            return [StandardEditCommand.cut, .copy, .paste, .delete, .selectAll].map { AnyView(EditCommandItem(command: $0)) }
        case .toolbar:
            return [AnyView(ToolbarToggleItem())]
        case .sidebar:
            return standard.contains("sidebar") ? [AnyView(SidebarToggleItem())] : []
        case .windowSize:
            return [AnyView(StandardItem(title: "Minimize", shortcut: KeyboardShortcut("m"), action: actions.minimize))]
        case .windowList:
            return [AnyView(WindowListItems(actions: actions))]
        case .singleWindowList:
            return actions.singleWindows.map { w in AnyView(StandardItem(title: w.title, shortcut: nil, action: w.open)) }
        case .help:
            return [AnyView(StandardItem(title: "\(actions.appName) Help", shortcut: nil, enabled: false, action: {}))]
        default:
            return []
        }
    }

    /// The default items of the groups no `CommandGroup(replacing:)`
    /// replaces (built in the commands host so their shortcuts work while
    /// the menus are closed).
    static func hostDefaults(_ contributions: [CommandContribution], actions: AppCommandActions) -> [AnyView] {
        var replaced = Set<CommandGroupPlacement>()
        var standard = Set<String>()
        for c in contributions {
            if case .group(let p, .replacing, _) = c { replaced.insert(p) }
            if case .standard(let name) = c { standard.insert(name) }
        }
        return standardMenus(appName: actions.appName).flatMap(\.groups).filter { !replaced.contains($0) }
            .flatMap { defaults($0, actions: actions, standard: standard) }
    }

    /// The menus from the evaluated contributions.
    static func menus(_ contributions: [CommandContribution], actions: AppCommandActions) -> [MenuBarMenu] {
        var placed: [CommandGroupPlacement: Placed] = [:]
        var custom: [(title: String, items: [AnyView])] = []
        var standard = Set<String>()
        for c in contributions {
            switch c {
            case .menu(let title, let content):
                if let i = custom.firstIndex(where: { $0.title == title }) {
                    custom[i].items.append(content)
                } else {
                    custom.append((title, [content]))
                }
            case .group(let placement, let position, let content):
                var p = placed[placement] ?? Placed()
                switch position {
                case .before: p.before.append(content)
                case .after: p.after.append(content)
                case .replacing: p.replacing = (p.replacing ?? []) + [content]
                }
                placed[placement] = p
            case .standard(let name):
                standard.insert(name)
            case .removeDefaults:
                break
            }
        }
        var out: [MenuBarMenu] = []
        for (index, menu) in standardMenus(appName: actions.appName).enumerated() {
            var sections: [AnyView] = []
            for g in menu.groups {
                let p = placed[g] ?? Placed()
                let items = p.before + (p.replacing ?? defaults(g, actions: actions, standard: standard)) + p.after
                if !items.isEmpty { sections.append(AnyView(MenuSectionView(items: items))) }
            }
            // Custom menus with a standard title join that menu.
            if let i = custom.firstIndex(where: { $0.title == menu.title }) {
                sections.append(AnyView(MenuSectionView(items: custom[i].items)))
                custom.remove(at: i)
            }
            if !sections.isEmpty { out.append(MenuBarMenu(title: menu.title, sections: sections)) }
            if index == 3 {
                // After View: the app's own menus.
                for m in custom where !standardMenus(appName: actions.appName).contains(where: { $0.title == m.title }) {
                    out.append(MenuBarMenu(title: m.title, sections: [AnyView(MenuSectionView(items: m.items))]))
                }
                custom.removeAll { m in !standardMenus(appName: actions.appName).contains { $0.title == m.title } }
            }
        }
        return out
    }
}

/// The items of one group.
struct MenuSectionView: View {
    let items: [AnyView]
    var body: some View {
        ForEach(Array(items.enumerated()), id: \.offset) { $0.element }
    }
}

/// The items of an open menu: its groups with separators between them.
struct MenuContentView: View {
    let sections: [AnyView]
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let palette = ControlPalette(scheme)
        ForEach(Array(sections.enumerated()), id: \.offset) { pair in
            if pair.offset > 0 {
                Rectangle().fill(palette.separator).frame(height: 1)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
            }
            pair.element
        }
    }
}

// MARK: - The bar

/// The menu bar's state: which menu is open.
@MainActor
@Observable
package final class MenuBarController {
    package private(set) var openIndex: Int?
    @ObservationIgnored var refs: [NodeRef] = []
    @ObservationIgnored var menus: [MenuBarMenu] = []
    @ObservationIgnored weak var services: WindowServices?
    @ObservationIgnored private var handle: PopupHandle?

    package init() {}

    package var menuTitles: [String] { menus.map(\.title) }

    /// P-033 (L-002): the overflow title's capture (the last ref).
    @ObservationIgnored var overflowRef = NodeRef()
    /// P-033 (L-002): the bar has no room for every title (the last layout
    /// placed the overflow title).
    package internal(set) var overflowShown = false

    /// The menus the bar has no room for (their titles lie outside it).
    var hiddenMenus: [Int] {
        menus.indices.filter { i in i >= refs.count || (refs[i].windowFrame.map { $0.minX < 0 } ?? true) }
    }

    package func open(_ i: Int) {
        guard menus.indices.contains(i), i < refs.count, let popups = services?.popups,
              var frame = refs[i].windowFrame else { return }
        // A menu whose title is in the overflow opens under the overflow
        // title (Left and Right step through every menu).
        if frame.minX < 0, let o = overflowRef.windowFrame { frame = o }
        handle?.dismiss()
        let menu = menus[i]
        openIndex = i
        services?.windowChrome.menuBarMenuOpen = true
        weak var me = self
        let h = popups.presentPopup(content: AnyView(MenuContentView(sections: menu.sections)),
                                    origin: CGPoint(x: frame.minX, y: frame.maxY), minWidth: 180, chrome: .menu,
                                    fallbackKeys: { k in
                                        guard let me, k.isDown else { return false }
                                        switch k.key {
                                        case .leftArrow: me.step(-1)
                                        case .rightArrow: me.step(1)
                                        default: return false
                                        }
                                        return true
                                    },
                                    onDismiss: {
                                        guard let me else { return }
                                        if me.openIndex == i {
                                            me.openIndex = nil
                                            me.services?.windowChrome.menuBarMenuOpen = false
                                            me.lastMenuClosed()
                                        }
                                    })
        handle = h
        if h == nil {
            openIndex = nil
            services?.windowChrome.menuBarMenuOpen = false
        }
    }

    package func close() {
        handle?.dismiss()
        handle = nil
        openIndex = nil
        services?.windowChrome.menuBarMenuOpen = false
    }

    /// B5-OPENVIEWS: an on-demand menu bar hides when its last menu closes,
    /// unless the pointer is over it.
    func lastMenuClosed() {
        guard let state = services?.windowChrome, state.menuBarOnDemand else { return }
        if let p = state.lastPointer, p.y <= MenuBarMetrics.height { return }
        state.menuBarRevealed = false
    }

    package func toggle(_ i: Int) {
        if openIndex == i { close() } else { open(i) }
    }

    func step(_ d: Int) {
        guard let i = openIndex, !menus.isEmpty else { return }
        open((i + d + menus.count) % menus.count)
    }

    /// F10: the first menu.
    package func openFirst() { open(0) }
}

/// The menu bar view at the top of a window.
struct MenuBarView: View {
    let model: CommandsModel
    let actions: AppCommandActions
    /// B5-OPENVIEWS: an on-demand bar over the top of the window, shown
    /// while `menuBarRevealed` or a menu is open.
    var onDemand: WindowChromeState?
    @Environment(\._windowServices) private var services
    @Environment(\.colorScheme) private var scheme
    @State private var controller = MenuBarController()

    var body: some View {
        _ = model.revision
        let menus = MenuAssembly.menus(model.ordered, actions: actions)
        let c = controller
        c.menus = menus
        c.services = services
        while c.refs.count < menus.count { c.refs.append(NodeRef()) }
        services?.menuBar = c
        let palette = ControlPalette(scheme)
        // P-033 (L-002): titles keep their full width; the ones the window
        // has no room for move into an overflow menu at the end of the bar.
        let bar = MenuBarTitlesLayout(controller: c) {
            ForEach(Array(menus.enumerated()), id: \.offset) { pair in
                MenuBarTitle(title: pair.element.title, index: pair.offset, isAppMenu: pair.offset == 0, controller: c)
                    .fixedSize()
                    .modifier(NodeCaptureModifier(ref: c.refs[pair.offset]))
            }
            MenuBarOverflowTitle(controller: c)
                .fixedSize()
                .modifier(NodeCaptureModifier(ref: c.overflowRef))
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .frame(height: MenuBarMetrics.height)
        .background(onDemand == nil ? palette.barBackground : palette.barBackground.opacity(0.97))
        .overlay(alignment: .bottom) { Rectangle().fill(palette.separator).frame(height: 1 / 3).allowsHitTesting(false) }
        .accessibilityControl(.menuBar, children: .contain)
        if let onDemand {
            // On demand: laid out at the top so menus open under their
            // titles, faded in and out, and taking no presses while hidden;
            // the content moves down under it (`OnDemandMenuBarInset`).
            let shown = onDemand.menuBarShown
            return AnyView(bar
                .shadow(color: Color.black.opacity(shown ? 0.12 : 0), radius: 3, y: 1)
                .opacity(shown ? 1 : 0)
                .animation(.easeOut(duration: 0.15), value: shown)
                .allowsHitTesting(shown)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top))
        }
        return AnyView(bar)
    }
}

enum MenuBarMetrics {
    static let height: CGFloat = 26
}

/// P-033 (L-002): the bar's titles at their natural widths from the leading
/// edge; when they do not all fit, the ones from the first that does not
/// (with room left for the overflow title) are placed outside the bar and
/// the overflow title (the last subview) follows the last one shown.
struct MenuBarTitlesLayout: Layout {
    let controller: MenuBarController

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = subviews.dropLast().map { $0.sizeThatFits(.unspecified).width }
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? widths.reduce(0, +), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let overflow = subviews.last else { return }
        let titles = subviews.dropLast()
        let widths = titles.map { $0.sizeThatFits(.unspecified).width }
        let more = overflow.sizeThatFits(.unspecified).width
        let shown = Self.shownCount(widths: widths, overflow: more, available: bounds.width)
        var x = bounds.minX
        let outside = CGPoint(x: -100_000, y: bounds.minY)
        for (i, v) in titles.enumerated() {
            let p = ProposedViewSize(width: widths[i], height: bounds.height)
            if i < shown {
                v.place(at: CGPoint(x: x, y: bounds.minY), proposal: p)
                x += widths[i]
            } else {
                v.place(at: outside, proposal: p)
            }
        }
        overflow.place(at: shown < widths.count ? CGPoint(x: x, y: bounds.minY) : outside,
                       proposal: ProposedViewSize(width: more, height: bounds.height))
        let overflowing = shown < widths.count
        MainActor.assumeIsolated {
            if controller.overflowShown != overflowing { controller.overflowShown = overflowing }
        }
    }

    /// How many titles show in `available` points: all when they fit,
    /// else as many as fit beside the overflow title.
    static func shownCount(widths: [CGFloat], overflow: CGFloat, available: CGFloat) -> Int {
        if widths.reduce(0, +) <= available + 0.5 { return widths.count }
        var x: CGFloat = 0, n = 0
        while n < widths.count, x + widths[n] + overflow <= available + 0.5 {
            x += widths[n]
            n += 1
        }
        return n
    }
}

/// P-033 (L-002): the overflow title ("»"), shown when the window is too
/// narrow for every menu title; its menu lists the menus left out, each as
/// a submenu.
struct MenuBarOverflowTitle: View {
    let controller: MenuBarController
    @Environment(\._windowServices) private var services
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false
    @State private var box = PopupBox()

    var body: some View {
        let palette = ControlPalette(scheme)
        let c = controller
        Text(verbatim: "»")
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 8)
            .frame(height: MenuBarMetrics.height - 4)
            .background {
                if hovered { RoundedRectangle(cornerRadius: 4).fill(palette.menuHighlight) }
            }
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .gesture(ControlPressGesture(onPressed: { p in if p { open(c) } }, onAction: {}))
            .help("More Menus")
            .accessibilityControl(.menuBarItem, label: "More Menus", actions: ["default": { open(c) }])
            .accessibilityHidden(!c.overflowShown)
    }

    private func open(_ c: MenuBarController) {
        let hidden = c.hiddenMenus.map { c.menus[$0] }
        guard !hidden.isEmpty else { return }
        c.close()
        let rows = ForEach(Array(hidden.enumerated()), id: \.offset) { pair in
            Menu(pair.element.title) { MenuContentView(sections: pair.element.sections) }
        }
        services?.windowChrome.menuBarMenuOpen = true
        let chrome = services?.windowChrome
        openPopup(services: services, ref: c.overflowRef, box: box, submenu: false, minWidth: 180,
                  onDismiss: { chrome?.menuBarMenuOpen = false; c.lastMenuClosed() }, content: AnyView(rows))
    }
}

/// P-033 (L-001): the window's content moves down by the on-demand menu
/// bar's height while the bar shows (with the bar's fade), so that the bar
/// covers nothing (the toolbar first); hidden, the content is where it was.
struct OnDemandMenuBarInset: ViewModifier {
    let state: WindowChromeState
    func body(content: Content) -> some View {
        let shown = state.menuBarShown
        // Kept at the window's top: a fixed-size content (Welcome) moves
        // down and loses its bottom 26 points meanwhile, rather than being
        // centred again (which moved the bar up out of the window).
        content
            .padding(.top, shown ? MenuBarMetrics.height : 0)
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .animation(.easeOut(duration: 0.15), value: shown)
    }
}

struct MenuBarTitle: View {
    let title: String
    let index: Int
    let isAppMenu: Bool
    let controller: MenuBarController
    @Environment(\.colorScheme) private var scheme
    @State private var hovered = false

    var body: some View {
        let palette = ControlPalette(scheme)
        let open = controller.openIndex == index
        Text(title)
            .font(isAppMenu ? .subheadline.weight(.semibold) : .subheadline)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: MenuBarMetrics.height - 4)
            .background {
                if open || hovered { RoundedRectangle(cornerRadius: 4).fill(open ? palette.fill : palette.menuHighlight) }
            }
            .contentShape(Rectangle())
            .onHover { h in
                hovered = h
                if h, let o = controller.openIndex, o != index { controller.open(index) }
            }
            .gesture(ControlPressGesture(onPressed: { p in if p { controller.toggle(index) } }, onAction: {}))
            .accessibilityControl(.menuBarItem, label: title, actions: ["default": { [controller, index] in controller.toggle(index) }])
    }
}

/// The standard items in the commands host (no layout; shortcuts only).
struct StandardCommandsHost: View {
    let model: CommandsModel
    let actions: AppCommandActions
    var body: some View {
        _ = model.revision
        let items = MenuAssembly.hostDefaults(model.ordered, actions: actions)
        return ForEach(Array(items.enumerated()), id: \.offset) { $0.element }
            .environment(\._inCommandHost, true)
    }
}
