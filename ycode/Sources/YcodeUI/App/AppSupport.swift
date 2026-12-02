import AppKit
import YcodeIDECore
import YcodeLanguage

/// One open workspace. Ycode opens `.xcodeproj`, `.xcworkspace` and package
/// folders; saving writes edited sources and changed projects (through the
/// byte-exact pbxproj writer).
@MainActor
public final class WorkspaceDocument: NSDocument {
    nonisolated(unsafe) public private(set) var model: WorkspaceModel?
    public static let typeName = "org.ycode.workspace"

    public override class var autosavesInPlace: Bool { false }

    nonisolated public override func read(from url: URL, ofType typeName: String) throws {
        model = try WorkspaceModel(url: url)
    }

    public override func makeWindowControllers() {
        guard let model else { return }
        // Also recorded by the document controller; noted here as well so
        // the list never depends on the bundle's document types.
        RecentProjects.shared.note(model.url)
        let wc = WorkspaceWindowController(session: WorkspaceSession(model: model))
        addWindowController(wc)
        wc.window?.center()
        wc.applyDefaultLayout()
        DeviceHubLaunch.openIfAsked(wc)
    }

    /// Saving goes through the window controller (editor files + projects),
    /// not NSDocument's file wrapper.
    public override func save(_ sender: Any?) {
        (windowControllers.first as? WorkspaceWindowController)?.saveDocument(sender)
    }
}

/// Opens any supported container as a `WorkspaceDocument`, so the app does
/// not depend on Info.plist document types when run unbundled.
@MainActor
public final class YcodeDocumentController: NSDocumentController {
    /// Projects, workspaces and packages open as workspaces; any other file
    /// as a single file (reference-ui-6.md §1.2.2, W3).
    public override func typeForContents(of url: URL) throws -> String {
        Self.isWorkspaceContainer(url) ? WorkspaceDocument.typeName : SourceFileDocument.typeName
    }
    public override func documentClass(forType typeName: String) -> AnyClass? {
        typeName == SourceFileDocument.typeName ? SourceFileDocument.self : WorkspaceDocument.self
    }
    public override var defaultType: String? { WorkspaceDocument.typeName }

    /// A project, a workspace, a `Package.swift` or a folder (a package
    /// folder; another folder still fails as a workspace).
    public static func isWorkspaceContainer(_ url: URL) -> Bool {
        if ["xcodeproj", "xcworkspace"].contains(url.pathExtension) || url.lastPathComponent == "Package.swift" { return true }
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// The open workspace window whose workspace contains `file`, the
    /// frontmost first (`windows` in front-to-back order).
    public static func workspaceWindow(containing file: URL, among windows: [WorkspaceWindowController]) -> WorkspaceWindowController? {
        windows.first { $0.session.model.root.containsForOpening(file) }
    }

    /// The open workspace windows, frontmost first.
    var workspaceWindows: [WorkspaceWindowController] {
        let byOrder = NSApp.orderedWindows.compactMap { $0.windowController as? WorkspaceWindowController }
        let all = documents.flatMap(\.windowControllers).compactMap { $0 as? WorkspaceWindowController }
        return byOrder + all.filter { wc in !byOrder.contains { $0 === wc } }
    }

    /// Every open request (Finder, `open`, the Open panel, recents, launch
    /// arguments). A file that an open workspace contains opens in that
    /// workspace's focused editor; other files get a window of their own
    /// (§1.2.2). Requests made while launching hold back the Welcome
    /// window (§1.2.1, W2).
    public override func openDocument(withContentsOf url: URL, display displayDocument: Bool,
                                      completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void) {
        // A result bundle opens as a test report of the front workspace window.
        if url.pathExtension == "xcresult", let wc = workspaceWindows.first {
            if displayDocument { wc.showWindow(nil) }
            wc.openResultBundle(url)
            completionHandler(wc.document as? NSDocument, true, nil)
            return
        }
        if !Self.isWorkspaceContainer(url), let wc = Self.workspaceWindow(containing: url, among: workspaceWindows) {
            if displayDocument { wc.showWindow(nil) }
            wc.handleOpenRequest(url)   // editor-area.md E.4
            completionHandler(wc.document as? NSDocument, true, nil)
            return
        }
        // A file asked for while a workspace is still opening (`open -a
        // Ycode Project.xcodeproj File.swift`, or a file right after the
        // launch's project) waits for it, then opens in its window if the
        // workspace holds it (#71).
        if !Self.isWorkspaceContainer(url), !pendingOpens.isEmpty {
            deferredFileOpens.append((url, displayDocument, completionHandler))
            return
        }
        openOnce(url, display: displayDocument, completionHandler: completionHandler) { done in
            super.openDocument(withContentsOf: url, display: displayDocument, completionHandler: done)
        }
    }

    /// State restoration reopens a workspace through here. It joins an
    /// open of the same workspace already under way (the launch's
    /// open-document request), so the workspace gets one window, and it
    /// holds the Welcome window back like any other open (#71).
    public override func reopenDocument(for urlOrNil: URL?, withContentsOf contentsURL: URL, display displayDocument: Bool,
                                        completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void) {
        openOnce(urlOrNil ?? contentsURL, display: displayDocument, completionHandler: completionHandler) { done in
            super.reopenDocument(for: urlOrNil, withContentsOf: contentsURL, display: displayDocument, completionHandler: done)
        }
    }

    /// Files whose open waits for a workspace being opened.
    private var deferredFileOpens: [(URL, Bool, (NSDocument?, Bool, (any Error)?) -> Void)] = []

    private func openDeferredFiles() {
        guard pendingOpens.isEmpty, !deferredFileOpens.isEmpty else { return }
        let files = deferredFileOpens
        deferredFileOpens = []
        // After the new window is set up (its document's window controller).
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                for (url, display, done) in files { self.openDocument(withContentsOf: url, display: display, completionHandler: done) }
            }
        }
    }

    /// Opens currently under way, by workspace path: the callers waiting
    /// for each.
    private var pendingOpens: [String: [(NSDocument?, Bool, (any Error)?) -> Void]] = [:]

    /// Runs `open` unless the same file is open or being opened: then the
    /// open window comes forward, or the request waits for the open under
    /// way and gets its document.
    private func openOnce(_ url: URL, display: Bool, completionHandler: @escaping (NSDocument?, Bool, (any Error)?) -> Void,
                          open: (@escaping (NSDocument?, Bool, (any Error)?) -> Void) -> Void) {
        let key = OpenRequestKey.path(url)
        if let existing = documents.first(where: { $0.fileURL.map(OpenRequestKey.path) == key }) {
            if display { existing.showWindows() }
            completionHandler(existing, true, nil)
            return
        }
        if pendingOpens[key] != nil {
            pendingOpens[key]?.append(completionHandler)
            return
        }
        pendingOpens[key] = [completionHandler]
        Self.launchGate.openRequested()
        open { [weak self] doc, wasOpen, error in
            MainActor.assumeIsolated {
                let waiting = self?.pendingOpens.removeValue(forKey: key) ?? []
                for (i, done) in waiting.enumerated() { done(doc, wasOpen || i > 0, error) }
                self?.openDeferredFiles()
                if Self.launchGate.openFinished(openDocuments: self?.documents.count ?? 0) { Self.showWelcome?() }
            }
        }
    }

    /// Launch-time bookkeeping for the Welcome window (§1.2.1).
    public static var launchGate = WelcomeLaunchGate()
    /// Shows the Welcome window (set by the app delegate).
    public static var showWelcome: (() -> Void)?

    /// File ▸ Open… (⌘O) is always available: unbundled (no Info.plist
    /// document types) AppKit would otherwise disable it.
    public override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(openDocument(_:)) ? true : super.validateUserInterfaceItem(item)
    }

    public override func runModalOpenPanel(_ openPanel: NSOpenPanel, forTypes types: [String]?) -> Int {
        openPanel.canChooseDirectories = true
        openPanel.treatsFilePackagesAsDirectories = false
        openPanel.allowedContentTypes = []
        return super.runModalOpenPanel(openPanel, forTypes: nil)
    }

    /// File ▸ Open Recent is Ycode's own (`RecentProjectsMenuDelegate`).
    /// A bundle that declares document types gets a second, AppKit-made
    /// "Open Recent" after Open… unless the document controller allows no
    /// recent documents; 0 is AppKit's documented way to say so
    /// (`reference-ui-6.md` §8 item 1, M1).
    /// Nonisolated: AppKit reads it on a background queue when it notes a
    /// recent document (a main-actor getter traps there).
    public nonisolated override var maximumRecentDocumentCount: Int { 0 }

    /// Every opened workspace is also recorded for File ▸ Open Recent and
    /// the Welcome window (`reference-ui-5.md` §3.2).
    public override func noteNewRecentDocumentURL(_ url: URL) {
        RecentProjects.shared.note(url)
        super.noteNewRecentDocumentURL(url)
    }

    public override func clearRecentDocuments(_ sender: Any?) {
        RecentProjects.shared.clear()
        super.clearRecentDocuments(sender)
    }
}

/// A menu-bar item built from a `CommandTable` command; `spec` keeps the
/// generic title and condition for `MenuBarDelegate`.
@MainActor
public final class CommandMenuItem: NSMenuItem {
    public var spec: MenuCommand?
}

/// A menu built from `CommandTable`; `path` names it ("View ▸ Inspectors").
@MainActor
public final class CommandMenu: NSMenu {
    public var path = ""
    /// For the Editor menu: the editor kind its items are for (§2.7, §2.8).
    public var editorKind: EditorKind = .source
    /// For the Editor menu: its items are Welcome's (no workspace window, P-006).
    public var isWelcomeEditor = false
}

/// Builds the menu bar from `CommandTable` (`specs/ide/reference-ui-5.md`
/// §1–§2): alternates (§1.2), section labels (§1.4), conditional items
/// (§1.5, hidden until `MenuBarDelegate` shows them) and no copies of the
/// system's items (§1.6).
@MainActor
public enum MainMenu {
    /// Menus whose contents AppKit or another delegate manages.
    static let foreignMenus: Set<String> = ["Ycode ▸ Services", "File ▸ Open Recent", "Editor ▸ Refactor"]

    public static func make() -> NSMenu {
        // §1.6: no second full-screen item from AppKit (the View menu has ⌃⌘F).
        UserDefaults.standard.register(defaults: ["NSFullScreenMenuItemEverywhere": false])
        let bar = NSMenu()
        for (title, items) in CommandTable.menus {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            top.submenu = menu(title, items, path: title)
            bar.addItem(top)
            if title == "Window" { NSApp?.windowsMenu = top.submenu }
            if title == "Editor", let m = top.submenu { markCheckedDisabled(in: m, kind: .source) }
            if title == "Help" { NSApp?.helpMenu = top.submenu }
        }
        return bar
    }

    static func menu(_ title: String, _ items: [MenuItemSpec], path: String? = nil) -> NSMenu {
        let path = path ?? title
        let m = CommandMenu(title: title)
        m.path = path
        if !foreignMenus.contains(path) { m.delegate = MenuBarDelegate.shared }
        var base: MenuCommand?
        for item in items {
            switch item {
            case .separator: m.addItem(.separator())
            case .label(let t): m.addItem(.sectionHeader(title: t))
            case .submenu(let t, let sub):
                let i = NSMenuItem(title: t, action: nil, keyEquivalent: "")
                i.submenu = menu(t, sub, path: path + " ▸ " + t)
                if t == "Refactor" { i.submenu?.delegate = RefactorMenuDelegate.shared }
                if path == "Ycode", t == "Services" { NSApp?.servicesMenu = i.submenu }
                if t == "Open Recent" { i.submenu?.delegate = RecentProjectsMenuDelegate.shared }
                m.addItem(i)
            case .command(let original):
                // Settings ▸ Key Bindings can change the shortcut.
                let c = KeyBindings.effective(original)
                m.addItem(MainMenu.item(for: c, base: c.isAlternate ? base : nil))
                if !c.isAlternate { base = c }
            }
        }
        return m
    }

    /// One command's item. An alternate whose key is spelled shifted
    /// ("⌥⌘<" under "⌥⌘,") uses its base's key plus ⇧, so AppKit pairs them.
    static func item(for c: MenuCommand, base: MenuCommand?) -> CommandMenuItem {
        var key = c.key, mods = c.modifiers
        if let base, !key.isEmpty, key != base.key, Key.shiftedBase[key] == base.key {
            key = base.key
            mods.insert(.shift)
        }
        let i = CommandMenuItem(title: c.title, action: Selector(c.action), keyEquivalent: key)
        i.spec = c
        i.keyEquivalentModifierMask = modifierFlags(mods, key: key)
        i.tag = c.tag
        i.isAlternate = c.isAlternate
        if AppCommands.handles(c.action) { i.target = AppCommands.shared }
        if !MenuConditions.isShown(c.condition, in: nil) { i.isHidden = true }
        applyGlyph(i)
        return i
    }

    /// P-013: Product's and Debug's glyph items carry their symbol from
    /// the moment the menu bar is built (asked of the system at run time;
    /// no artwork ships), not only once a menu has been updated.
    static func applyGlyph(_ i: CommandMenuItem) {
        guard i.image == nil, let c = i.spec, let name = MenuIcons.symbol(for: c) else { return }
        i.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    /// Disabled items that show a check mark (`EditorMenu.checkedDisabled`).
    static func markCheckedDisabled(in menu: NSMenu, kind: EditorKind) {
        let titles = EditorMenu.checkedDisabled[kind] ?? []
        guard !titles.isEmpty else { return }
        for i in menu.items {
            if let s = i.submenu { markCheckedDisabled(in: s, kind: kind) }
            if titles.contains(i.title), let c = (i as? CommandMenuItem)?.spec, !c.isAvailable { i.state = .on }
        }
    }

    /// Puts back a shortcut the system changed (§1.6: AppKit rebinds the
    /// ⌃⌘F full-screen item to fn-F).
    static func restoreShortcut(_ i: CommandMenuItem) {
        guard let c = i.spec, !c.isAlternate, !c.key.isEmpty else { return }
        let mask = modifierFlags(c.modifiers, key: c.key)
        if i.keyEquivalent != c.key || i.keyEquivalentModifierMask != mask {
            i.keyEquivalent = c.key
            i.keyEquivalentModifierMask = mask
        }
    }

    static func modifierFlags(_ m: MenuCommand.Modifiers, key: String) -> NSEvent.ModifierFlags {
        var mask: NSEvent.ModifierFlags = []
        if m.contains(.command) { mask.insert(.command) }
        if m.contains(.shift) { mask.insert(.shift) }
        if m.contains(.option) { mask.insert(.option) }
        if m.contains(.control) { mask.insert(.control) }
        // Function keys carry no implicit modifier (an empty mask; AppKit
        // takes .function only on its own items).
        return mask
    }

    /// An item's shortcut in canonical notation ("" for none).
    static func canonicalShortcut(_ i: NSMenuItem) -> String {
        guard !i.keyEquivalent.isEmpty else { return "" }
        let f = i.keyEquivalentModifierMask
        var m: MenuCommand.Modifiers = []
        if f.contains(.command) { m.insert(.command) }
        if f.contains(.shift) { m.insert(.shift) }
        if f.contains(.option) { m.insert(.option) }
        if f.contains(.control) { m.insert(.control) }
        return Shortcut.canonical(key: i.keyEquivalent, modifiers: m)
    }

    /// Every shortcut in the table (§1.6: the system's items give way).
    static let tableShortcuts: Set<String> = Set(CommandTable.allCommands.map(\.canonicalShortcut).filter { !$0.isEmpty })
    /// System items that repeat one of the table's commands under another
    /// action (the table has its own window-tab and full-screen items).
    static let systemDuplicateActions: Set<String> = [
        "toggleFullScreen:", "toggleTabBar:", "toggleTabOverview:", "selectNextTab:", "selectPreviousTab:",
    ]

    /// Removes items the system added to a table menu whose shortcut is
    /// one of the table's, or which repeat one of its commands
    /// (reference-ui-5.md §1.6: "Close All ⌥⇧⌘W", the fn-F full-screen
    /// item, AppKit's window-tab items).
    static func removeSystemConflicts(in menu: NSMenu) {
        for i in menu.items.reversed() where !(i is CommandMenuItem) && !i.isSeparatorItem && !i.isSectionHeader && i.submenu == nil {
            let action = i.action.map(NSStringFromSelector) ?? ""
            if tableShortcuts.contains(canonicalShortcut(i)) || systemDuplicateActions.contains(action) { menu.removeItem(i) }
        }
    }

    /// Removes an "Open Recent" submenu the system added to the File menu
    /// (`reference-ui-6.md` §8 item 1, M1): the table's is a `CommandMenu`.
    /// `YcodeDocumentController.maximumRecentDocumentCount` keeps AppKit
    /// from adding one; this catches one that shows up anyway.
    static func removeSystemRecentMenus(in menu: NSMenu) {
        let clear = NSSelectorFromString("clearRecentDocuments:")
        for i in menu.items.reversed() where !(i is CommandMenuItem) {
            guard let sub = i.submenu, !(sub is CommandMenu) else { continue }
            if i.title == "Open Recent" || sub.items.contains(where: { $0.action == clear }) { menu.removeItem(i) }
        }
    }

    /// Whether an item is the system's "Send <app> Feedback to Apple"
    /// item, which AppKit puts at the top of the Help menu when the menu
    /// is first read or shown.
    static func isSystemFeedbackItem(_ i: NSMenuItem) -> Bool {
        guard !(i is CommandMenuItem), !i.isSeparatorItem else { return false }
        let action = i.action.map(NSStringFromSelector) ?? ""
        return action.localizedCaseInsensitiveContains("feedback") || (i.title.hasPrefix("Send ") && i.title.hasSuffix(" Feedback to Apple"))
    }

    /// Removes the system feedback item and the separator AppKit puts
    /// under it (`reference-ui-6.md` §8 item 2, M2). The table's Help
    /// menu starts with Developer Documentation, never a separator.
    static func removeSystemFeedbackItem(in menu: NSMenu) {
        guard menu.items.contains(where: isSystemFeedbackItem) else { return }
        for i in menu.items.reversed() where isSystemFeedbackItem(i) { menu.removeItem(i) }
        while let first = menu.items.first, first.isSeparatorItem, !(first is CommandMenuItem) { menu.removeItem(first) }
    }

    /// Shows only the separators that still divide visible items (§1.5).
    static func collapseSeparators(in menu: NSMenu) {
        let items = menu.items
        let shown = MenuConditions.visibleSeparators(isSeparator: items.map(\.isSeparatorItem),
                                                     isVisible: items.map { !$0.isHidden && !$0.isAlternate })
        for (i, item) in items.enumerated() where item.isSeparatorItem { item.isHidden = !shown[i] }
    }
}

/// Fills Editor ▸ Refactor with the code actions last fetched at the caret
/// of the key workspace window (after Rename…), and starts a new fetch.
@MainActor
final class RefactorMenuDelegate: NSObject, NSMenuDelegate {
    static let shared = RefactorMenuDelegate()
    static let dynamicTag = 9_917

    func menuNeedsUpdate(_ menu: NSMenu) {
        for item in menu.items where item.tag == Self.dynamicTag { menu.removeItem(item) }
        guard let wc = NSApp.keyWindow?.windowController as? WorkspaceWindowController else { return }
        Self.fill(menu, with: wc.cachedCodeActions, target: wc)
        Task { await wc.codeActionsAtCaret() }
    }

    static func fill(_ menu: NSMenu, with actions: [CodeAction], target: AnyObject) {
        // Actions already behind a fixed Refactor item (RefactorCatalog) are not repeated.
        let refactors = RefactorCatalog.unmatched(actions).map { ($0, actions[$0]) }
        guard !refactors.isEmpty else { return }
        let sep = NSMenuItem.separator()
        sep.tag = dynamicTag
        menu.addItem(sep)
        for (i, a) in refactors {
            let item = NSMenuItem(title: a.title, action: #selector(WorkspaceWindowController.performCachedCodeAction(_:)), keyEquivalent: "")
            item.tag = dynamicTag
            item.representedObject = i
            item.target = target
            menu.addItem(item)
        }
    }
}

/// Fills File ▸ Open Recent from `RecentProjects` (`reference-ui-5.md`
/// §3.2): the entries newest first, then a separator and Clear Menu.
@MainActor
final class RecentProjectsMenuDelegate: NSObject, NSMenuDelegate {
    static let shared = RecentProjectsMenuDelegate()
    static let clearTitle = "Clear Menu"

    func menuNeedsUpdate(_ menu: NSMenu) { Self.fill(menu, with: RecentProjects.shared.urls) }

    static func fill(_ menu: NSMenu, with urls: [URL]) {
        menu.removeAllItems()
        for (url, title) in zip(urls, RecentProjects.menuTitles(urls)) {
            let item = NSMenuItem(title: title, action: #selector(AppDelegate.openRecentProject(_:)), keyEquivalent: "")
            item.representedObject = url
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
        }
        if !urls.isEmpty { menu.addItem(.separator()) }
        menu.addItem(NSMenuItem(title: clearTitle, action: #selector(AppDelegate.clearRecentProjects(_:)), keyEquivalent: ""))
    }
}

/// App delegate: installs the menu bar, opens the workspaces given at
/// launch, and otherwise shows the Welcome window.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    /// The Welcome window, once shown.
    public private(set) var welcome: WelcomeWindowController?

    public override init() {
        _ = YcodeDocumentController() // the first instance becomes shared
        super.init()
    }

    public func applicationWillFinishLaunching(_ n: Notification) {
        LayoutProbe.prepareIfRequested()
        MotionProbe.prepareIfRequested()
        MainThreadWatchdog.startIfRequested()
        // Outside its bundle the app has no .icns (make-app.sh adds it).
        if Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") == nil { NSApp.applicationIconImage = ProductIcon.image }
        DeveloperTools.prefetch()
        SheetButtonStates.install()   // P-198: sheet push buttons' states
        NSApp.mainMenu = MainMenu.make()
        // swiftlint:disable:next discarded_notification_center_observer - lives as long as the app
        NotificationCenter.default.addObserver(forName: Preferences.didChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                NSApp.mainMenu = MainMenu.make()
                NSApp.appearance = Preferences.shared.nsAppearance
            }
        }
        NSApp.appearance = Preferences.shared.nsAppearance
    }

    public func applicationDidFinishLaunching(_ n: Notification) {
        // YCODE_LAYOUT_PROBE: measure the chrome, write the report, quit.
        if LayoutProbe.startIfRequested() { return }
        // YCODE_MOTION_PROBE: time the inspector's slide, write it, quit.
        if MotionProbe.startIfRequested() { return }
        // P-197: Ycode's tooltips in every window, before any workspace opens.
        ToolTipPresenter.shared.install(on: nil)
        YcodeDocumentController.showWelcome = { [weak self] in self?.showWelcomeWindow(nil) }
        if case .open(let all) = LaunchAction.decide(arguments: Array(CommandLine.arguments.dropFirst()), openDocumentCount: 0) {
            // Gauge traces open in a profiler window (specs/ide/profiler.md §6).
            let (traces, paths) = GaugeSettings.tracePaths(all)
            for t in traces {
                do { try GaugeWindowController.show(traceAt: URL(fileURLWithPath: t)) } catch { NSApp.presentError(error) }
            }
            for a in paths {
                NSDocumentController.shared.openDocument(withContentsOf: URL(fileURLWithPath: a), display: true) { _, _, error in
                    if let error { NSApp.presentError(error) }
                }
            }
        }
        // After restored windows (if any) have reopened. A document being
        // opened at launch (Finder, `open`, arguments) holds the Welcome
        // window back; it shows only if, in the end, nothing is open
        // (reference-ui-6.md §1.2.1, W2).
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if YcodeDocumentController.launchGate.launchCheck(openDocuments: NSDocumentController.shared.documents.count) {
                    self.showWelcomeWindow(nil)
                }
                RuntimeSetupWindowController.offerAtFirstLaunch()
            }
        }
    }

    /// Window ▸ Welcome to Ycode (⇧⌘1).
    @discardableResult
    @objc public func showWelcomeWindow(_ sender: Any?) -> WelcomeWindowController {
        let w = welcome ?? WelcomeWindowController()
        welcome = w
        w.present()
        return w
    }

    /// Clicking the Dock icon with no window open shows the Welcome window.
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWelcomeWindow(nil) }
        return true
    }

    /// File ▸ Open Recent ▸ <entry>. The Welcome window stays open.
    @objc public func openRecentProject(_ sender: Any?) {
        guard let url = (sender as? NSMenuItem)?.representedObject as? URL else { return }
        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
            if let error { NSApp.presentError(error) }
        }
    }

    /// File ▸ Open Recent ▸ Clear Menu: empties the menu and the Welcome list.
    @objc public func clearRecentProjects(_ sender: Any?) {
        RecentProjects.shared.clear()
        NSDocumentController.shared.clearRecentDocuments(nil)
    }

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(clearRecentProjects(_:)) { return !RecentProjects.shared.urls.isEmpty }
        return true
    }

    /// Ycode ▸ Settings… (Command-,).
    @objc public func showSettings(_ sender: Any?) {
        SettingsWindowController.shared.showWindow(sender)
    }

    public func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }
}
