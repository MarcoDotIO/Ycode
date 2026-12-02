import AppKit
import YcodeIDECore

/// Beta 6, B6-TABS: the tabs' tooltips, the jump bar's segment menus
/// (P-074, P-075), the Related Items menu (P-076) and the edited state
/// (P-069).
extension WorkspaceWindowController {
    func installB6Tabs() {
        // The tabs' tooltips name the project and groups that hold the file.
        editorArea.groupPath = { [weak self] url in
            guard let self else { return "" }
            return self.jumpPath(for: url).dropLast().map(\.0).joined(separator: " \u{203A} ")
        }
        for e in editorArea.allEditors { wireJumpBarMenus(e) }
        let configure = editorArea.configure
        editorArea.configure = { [weak self] e in
            configure?(e)
            self?.wireJumpBarMenus(e)
        }
    }

    /// The editor's jump bar: its segments open their menus; its grid
    /// button opens Related Items.
    func wireJumpBarMenus(_ e: SourceEditorController) {
        e.jumpBar.pathState.onSegment = { [weak self, weak e] segment, rect in
            guard let self, let e else { return }
            self.editorArea.focus(e)
            let menu = self.jumpBarSegmentMenu(segment, in: e)
            if self.window?.isVisible == true, !JumpBarMenuTesting.suppressPopUp {
                menu.popUp(positioning: menu.items.first { $0.state == .on }, at: NSPoint(x: rect.minX, y: rect.maxY), in: e.jumpBar)
            }
        }
        e.onRelatedItems = { [weak self, weak e] in
            guard let self, let e else { return }
            self.editorArea.withFocus(e) { _ = self.popUpRelatedItemsMenu() }
        }
    }

    // MARK: Segment menus (P-074)

    /// The menu of a segment of `e`'s jump bar (built, not shown).
    func jumpBarSegmentMenu(_ s: JumpBar.Segment, in e: SourceEditorController) -> NSMenu {
        let target = JumpBarMenuTarget { [weak self, weak e] action in
            guard let self, let e else { return }
            self.editorArea.withFocus(e) { self.performJumpBarAction(action) }
        }
        segmentMenuTarget = target
        let items: [JumpBarMenuItem]
        switch s {
        case .component(let i):
            guard let path = e.fileURL?.path else { return JumpBarMenuBuilder.menu("", [.noItems], target: target) }
            items = JumpBarSegmentMenus.menu(segment: i, path: path, root: session.model.root)
        case .symbol:
            // The document items with their filter field (§7).
            let m = JumpBarFilterMenu(rows: symbolMenuItems(e), target: target)
            B6TabsState.of(self).filterMenu = m
            return m.menu
        }
        return JumpBarMenuBuilder.menu("", items, target: target)
    }

    /// The symbol segment's rows: the outline with MARK sections and tiles.
    func symbolMenuItems(_ e: SourceEditorController) -> [JumpBarMenuItem] {
        let symbols = e.documentSymbols
        let text = e.textView.string
        let current = DocumentSymbols.enclosing(symbols, line: e.currentLine, text: text as NSString, index: e.textView.lineIndex)
        return JumpBarSegmentMenus.symbolMenu(symbols, marks: e.language.isCode ? SourceMark.marks(in: text) : [], current: current)
    }

    /// Runs a jump-bar menu row's action in the focused editor.
    func performJumpBarAction(_ a: JumpBarMenuItem.Action) {
        switch a {
        case .none: break
        case .open(let path, let line):
            open(path: path, line: line)
        case .line(let line):
            editor.reveal(line: line)
        case .clearRecentFiles:
            navigator.recentFiles = []
            updateUserState { $0.recentFiles = [] }
        case .setRecentFilesLimit(let n):
            RelatedItemsMenu.recentLimit = n
        }
    }

    /// View ▸ Editor ▸ Show Document Items (⌃6): the symbol segment's menu,
    /// with its filter field, under the segment (or the bar's end).
    @discardableResult
    public func popUpDocumentItemsMenu() -> NSMenu {
        let e = editor, bar = e.jumpBar
        let menu = jumpBarSegmentMenu(.symbol, in: e)
        if window?.isVisible == true, !JumpBarMenuTesting.suppressPopUp {
            let views = bar.views(of: .symbol)
            let r = views.map { bar.convert($0.frame, from: $0.superview) }.reduce(NSRect.null) { $0.union($1) }
            let at = r.isNull ? NSPoint(x: bar.bounds.maxX - 200, y: bar.bounds.maxY) : NSPoint(x: r.minX, y: r.maxY)
            menu.popUp(positioning: nil, at: at, in: bar)
        }
        return menu
    }

    /// The last document-items menu (tests).
    var documentItemsFilterMenu: JumpBarFilterMenu? { B6TabsState.of(self).filterMenu }

    // MARK: Related Items (P-076)

    /// The Related Items rows for the focused editor.
    var relatedItems: [JumpBarMenuItem] {
        let current = editor.fileURL?.path
        let local: Set<GitRepository.FileStatus> = [.modified, .added, .renamed, .conflicted]
        let modified = sourceControl.lastStatus.filter { local.contains($0.value) }.map(\.key).sorted {
            ($0 as NSString).lastPathComponent.localizedStandardCompare(($1 as NSString).lastPathComponent) == .orderedAscending
        }
        return RelatedItemsMenu.items(recent: navigator.recentFiles.reversed(), modified: modified,
                                      counterparts: current.map { Counterparts.of($0, in: workspaceFiles) } ?? [], current: current)
    }

    /// Opens Related Items at the focused jump bar's left end (the grid
    /// button and ⌃1), in one frame. Returns the menu (shown only while the
    /// window is on screen).
    @discardableResult
    public func popUpRelatedItemsMenu() -> NSMenu {
        let target = JumpBarMenuTarget { [weak self] action in self?.performJumpBarAction(action) }
        segmentMenuTarget = target
        let menu = JumpBarMenuBuilder.menu(RelatedItemsMenu.title, relatedItems, target: target)
        if window?.isVisible == true {
            let bar = editor.jumpBar
            menu.popUp(positioning: nil, at: NSPoint(x: CGFloat(JumpBarLeading.gridX), y: bar.isFlipped ? bar.bounds.maxY : 0), in: bar)
        }
        return menu
    }

    /// The last menu's target (menus hold their targets weakly).
    var segmentMenuTarget: JumpBarMenuTarget? {
        get { B6TabsState.of(self).target }
        set { B6TabsState.of(self).target = newValue }
    }

    // MARK: Edited state (P-069)

    /// Whether the focused editor's file has unsaved changes.
    var isWindowDocumentEdited: Bool { editor.emptyView == nil && editor.fileURL != nil && editor.isDirty }

    /// The focused document's edited state changed (or may have): the title
    /// gains or loses " — Edited".
    func noteEditedState() {
        noteEditedBadges()
        let s = B6TabsState.of(self)
        guard s.titleEdited != isWindowDocumentEdited else { return }
        s.titleEdited = isWindowDocumentEdited
        updateWindowTitle()
    }

    /// The files with unsaved changes (every editor's).
    var editedFilePaths: Set<String> { Set(editorArea.allEditors.filter(\.isDirty).compactMap { $0.fileURL?.path }) }

    /// Git's letters, and "M" on a file edited and not yet written, in a
    /// repository (P-069: the badge shows as soon as the file is edited).
    func statusWithEdits(_ status: [String: GitRepository.FileStatus]) -> [String: GitRepository.FileStatus] {
        guard repository != nil else { return status }
        var s = status
        for p in editedFilePaths where s[p] == nil { s[p] = .modified }
        return s
    }

    /// The set of edited files changed: the navigator's letters follow.
    func noteEditedBadges() {
        let st = B6TabsState.of(self), now = editedFilePaths
        guard st.badgedEdits != now else { return }
        st.badgedEdits = now
        navigator.setFileStatus(statusWithEdits(sourceControl.lastStatus))
    }

    /// A file was written: the title loses " — Edited" and the file's
    /// source control badge is read again (the "M" appears once written).
    func documentWritten(_ url: URL) {
        noteEditedState()
        DispatchQueue.main.async { [weak self] in self?.refreshFileStatus(nil) }
    }
}

/// Per-window state of this file (an extension cannot add stored
/// properties).
@MainActor
final class B6TabsState {
    var target: JumpBarMenuTarget?
    var titleEdited = false
    var badgedEdits: Set<String> = []
    /// The last document-items menu (it owns its field's delegate).
    var filterMenu: JumpBarFilterMenu?
    nonisolated(unsafe) static var key = 0

    static func of(_ wc: WorkspaceWindowController) -> B6TabsState {
        if let s = objc_getAssociatedObject(wc, &key) as? B6TabsState { return s }
        let s = B6TabsState()
        objc_setAssociatedObject(wc, &key, s, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return s
    }
}

/// Tests that click through `NSWindow.sendEvent` keep the menus from
/// running their modal tracking (the menu is still built and counted).
@MainActor
public enum JumpBarMenuTesting {
    public static var suppressPopUp = false
}
