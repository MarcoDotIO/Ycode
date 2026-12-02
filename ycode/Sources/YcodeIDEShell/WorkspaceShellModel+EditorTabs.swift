import Foundation
import Observation
import YcodeIDECore

/// One editor tab of the Linux IDE: its panes (the live ones are the
/// workspace's `panes` while the tab is selected), pinned or not, and
/// whether its empty pane shows the Start Page (File ▸ New ▸ Tab, P-032).
public struct ShellEditorTab: Identifiable, Equatable, Sendable {
    public let id: Int
    public var panes: [ShellEditorPane]
    public var focused: Int
    public var sideBySide: Bool
    public var isPinned = false
    public var showsStartPage = false
    /// Rename mode's tab (spec §5): the file's name (nil: an ordinary tab).
    public var renameFile: String?

    public var focusedPath: String? { panes.indices.contains(focused) ? panes[focused].path : panes.first?.path }
}

/// The editor tabs of the workspace window, as the macOS IDE's editor area
/// has them (P-063, P-032; `specs/ide/editor-area.md` §Tabs,
/// `reference-ui-2.md` §8): the bar shows with View ▸ Show Editor Tab Bar
/// or with two or more tabs; File ▸ New ▸ Tab (⌘T) adds a tab after the
/// current one showing the Start Page (or the same file, Settings ▸
/// Navigation); ⌘W closes the tab while there are two or more; ⌘{ / ⌘}
/// select the previous or next tab, wrapping; View ▸ Pin Editor Tab (⇧⌘P)
/// pins the tab, and opening a file from the navigator while the current
/// tab is pinned opens it in a new tab to its right.
@MainActor
@Observable
public final class ShellEditorTabs {
    /// The tabs; the selected one's panes are kept in `panes` while it is
    /// selected (its entry here is refreshed when another tab is selected).
    public internal(set) var tabs: [ShellEditorTab] = [ShellEditorTab(id: 0, panes: [ShellEditorPane(id: 0, path: nil)], focused: 0, sideBySide: true)]
    public internal(set) var selected = 0
    /// View ▸ Show Editor Tab Bar.
    public var showsBar = false
    /// The tab under the pointer: it shows its × and pin.
    public var hovered: Int?
    /// A tab being closed: drawn collapsing where it was (`EditorTabMotion.close`).
    public internal(set) var closing: (index: Int, tab: ShellEditorTab, title: String, start: Date)?
    /// The selected capsule's last move: from which tab and when (5 frames).
    public internal(set) var selectionMove: (from: Int, start: Date)?
    /// The Start Page's search (P-032).
    public let startPage = ShellStartPageModel()
    /// Recent files start at this history entry (Related Items ▸ Recent
    /// Files ▸ Clear Menu).
    public internal(set) var recentsStart = 0
    @ObservationIgnored var nextID = 1

    public init() {}

    public var isBarVisible: Bool { EditorTabPolicy.isBarVisible(shown: showsBar, tabCount: tabs.count) }
    public var selectedTab: ShellEditorTab { tabs[min(selected, tabs.count - 1)] }
}

/// The Start Page's field and its results: an empty query lists the recent
/// files; typing searches the workspace's files and symbols as Open Quickly
/// does (`FuzzyMatch`).
@MainActor
@Observable
public final class ShellStartPageModel {
    public var query = "" { didSet { if query != oldValue { search() } } }
    public private(set) var results: [FuzzyMatch.Candidate] = []
    /// Bumped when a Start Page appears, so the view focuses its field.
    public internal(set) var focusCount = 0
    @ObservationIgnored var candidates: [FuzzyMatch.Candidate] = []
    @ObservationIgnored var indexTask: Task<Void, Never>?

    public init() {}

    func load(root: NavigatorNode) {
        indexTask?.cancel()
        indexTask = Task { [weak self] in
            let fresh = await Task.detached { FuzzyMatch.candidates(in: root) }.value
            guard let self, !Task.isCancelled else { return }
            self.candidates = fresh
            self.search()
            self.indexTask = nil
        }
    }

    /// Waits for the candidates (tests, drivers).
    public func indexIdle() async {
        while let t = indexTask { await t.value }
    }

    func search() {
        results = query.trimmingCharacters(in: .whitespaces).isEmpty ? [] : FuzzyMatch.search(query, in: candidates)
    }
}

extension WorkspaceShellModel {
    // MARK: The selected tab's state

    /// Writes the live panes into the selected tab's entry.
    func snapshotEditorTab() {
        let t = editorTabs, p = panes
        guard t.tabs.indices.contains(t.selected) else { return }
        var cur = t.tabs[t.selected]
        var list = p.panes
        if list.indices.contains(p.focused) { list[p.focused].symbolTitle = jumpBarLastItem }
        cur.panes = list
        cur.focused = p.focused
        cur.sideBySide = p.sideBySide
        t.tabs[t.selected] = cur
    }

    /// Makes tab `i`'s panes the live ones and shows its focused file.
    func loadEditorTab(_ i: Int) {
        let t = editorTabs, p = panes
        guard t.tabs.indices.contains(i) else { return }
        let tab = t.tabs[i]
        t.selected = i
        p.panes = tab.panes
        p.focused = min(tab.focused, tab.panes.count - 1)
        p.sideBySide = tab.sideBySide
        showFocusedPane()
        if tab.showsStartPage, tab.focusedPath == nil { prepareStartPage() }
    }

    // MARK: Commands

    /// File ▸ New ▸ Tab (⌘T): a tab after the current one, showing the Start
    /// Page (or, with New Editor Tabs Open With: Same Document, the file).
    public func newEditorTab() {
        sourceControl.hidePane()
        testing.hideReport()
        snapshotEditorTab()
        let t = editorTabs, p = panes
        let same = Preferences.shared.newEditorTabsOpenWith == .sameDocument
        let path = same ? document?.path : nil
        let pane = ShellEditorPane(id: p.nextID, path: path)
        p.nextID += 1
        let tab = ShellEditorTab(id: t.nextID, panes: [pane], focused: 0, sideBySide: true, showsStartPage: !same)
        t.nextID += 1
        let from = t.selected
        t.tabs.insert(tab, at: t.selected + 1)
        t.selectionMove = (from, Date())
        loadEditorTab(t.selected + 1)
        editorFocusCount += 1
    }

    /// File ▸ Duplicate Editor Tab / Open in New Tab: a new tab showing `path`.
    public func openInNewEditorTab(_ path: String?) {
        snapshotEditorTab()
        let t = editorTabs, p = panes
        let pane = ShellEditorPane(id: p.nextID, path: nil)
        p.nextID += 1
        t.tabs.insert(ShellEditorTab(id: t.nextID, panes: [pane], focused: 0, sideBySide: true), at: t.selected + 1)
        t.nextID += 1
        t.selectionMove = (t.selected, Date())
        loadEditorTab(t.selected + 1)
        if let path { open(path) }
    }

    /// Selects tab `i` (a click on it, ⌘{ / ⌘}).
    public func selectEditorTab(_ i: Int) {
        let t = editorTabs
        guard t.tabs.indices.contains(i), i != t.selected else { return }
        snapshotEditorTab()
        t.selectionMove = (t.selected, Date())
        loadEditorTab(i)
    }

    /// Navigate ▸ Show Next Tab (⌘}) / Show Previous Tab (⌘{), wrapping.
    public func selectNeighbourEditorTab(forward: Bool) {
        let n = editorTabs.tabs.count
        guard n > 1 else { return }
        selectEditorTab((editorTabs.selected + (forward ? 1 : n - 1)) % n)
    }

    /// Closes tab `i` (its ×, or ⌘W on the selected one); false when it is
    /// the last tab. The tab collapses (+70 → +320 ms, ease-out).
    @discardableResult
    public func closeEditorTab(_ i: Int) -> Bool {
        let t = editorTabs
        guard t.tabs.count > 1, t.tabs.indices.contains(i) else { return false }
        snapshotEditorTab()
        if editor?.isDirty == true, i == t.selected { _ = saveCurrent() }
        let closed = t.tabs[i]
        let title = editorTabDescriptor(closed).title
        let next = EditorTabPolicy.selectionAfterClosing(i, selected: t.selected, count: t.tabs.count)
        let wasSelected = i == t.selected
        t.tabs.remove(at: i)
        t.hovered = nil
        if wasSelected {
            loadEditorTab(next)
        } else {
            t.selected = next
        }
        // The collapse's clock starts once the next tab's file is shown.
        t.selectionMove = nil
        t.closing = (i, closed, title, Date())
        return true
    }

    /// Rename mode's own tab (spec §5): a tab after the current one on the
    /// same file, titled with a pencil and the file's name; the mode's view
    /// covers its editor.
    /// `path`: the document the mode was built for (review S4: the current
    /// document may have changed while the server answered).
    public func openRenameEditorTab(path: String? = nil) {
        let path = path ?? document?.path
        let name = path.map { ($0 as NSString).lastPathComponent }
        openInNewEditorTab(path)
        editorTabs.tabs[editorTabs.selected].renameFile = name ?? EditorTabTitles.newTab
    }

    /// Closes rename mode's tab (Escape, Cancel or Rename).
    public func closeRenameEditorTab() {
        let t = editorTabs
        guard let i = t.tabs.firstIndex(where: { $0.renameFile != nil }) else { return }
        if !closeEditorTab(i) { t.tabs[i].renameFile = nil }
    }

    /// View ▸ Pin Editor Tab (⇧⌘P), or the tab's pin button.
    public func togglePinEditorTab(_ i: Int? = nil) {
        let t = editorTabs
        let k = i ?? t.selected
        guard t.tabs.indices.contains(k) else { return }
        t.tabs[k].isPinned.toggle()
    }

    /// View ▸ Show / Hide Editor Tab Bar.
    public func toggleEditorTabBar() { editorTabs.showsBar.toggle() }

    /// A file chosen in the navigator: in a new tab to the right when the
    /// current tab is pinned (or another tab shows it: that tab is selected).
    public func openFromNavigator(_ path: String) {
        snapshotEditorTab()
        let t = editorTabs
        switch EditorTabPolicy.openTarget(path: path, currentPath: document?.path, currentPinned: t.selectedTab.isPinned,
                                          openInTabs: false, tabPaths: t.tabs.map { $0.panes.compactMap(\.path) }) {
        case .current: open(path)
        case .select(let i): selectEditorTab(i); if document?.path != path { open(path) }
        case .newTab: openInNewEditorTab(path)
        }
    }

    // MARK: What the bar shows

    /// What tab `tab` shows (the selected one from the live panes).
    public func editorTabDescriptor(_ tab: ShellEditorTab) -> EditorTabDescriptor {
        let isSelected = editorTabs.tabs.indices.contains(editorTabs.selected) && editorTabs.tabs[editorTabs.selected].id == tab.id
        let path = isSelected ? panes.focusedPane.path : tab.focusedPath
        let content: EditorTabDescriptor.Content
        if let name = tab.renameFile {
            content = .rename(name)
        } else if let path {
            content = .file(path)
        } else {
            content = tab.showsStartPage ? .startPage : .empty
        }
        return EditorTabDescriptor(content: content, isPinned: tab.isPinned)
    }

    /// The tabs' descriptors, in order.
    public var editorTabDescriptors: [EditorTabDescriptor] { editorTabs.tabs.map(editorTabDescriptor) }

    /// The rich tooltip of a tab showing a file: its name, then the
    /// project and groups that hold it.
    public func editorTabToolTip(_ d: EditorTabDescriptor) -> EditorTabToolTip? {
        guard let p = d.path else { return nil }
        return EditorTabToolTip.of(path: p, components: jumpPath(for: p).map { ($0.title, $0.symbol) })
    }

    /// Whether the selected tab's focused pane shows the Start Page.
    public var showsStartPage: Bool { editorTabs.selectedTab.showsStartPage && panes.focusedPane.path == nil }

    /// Whether a tab other than the selected one shows `path` (its
    /// document stays open when the selected tab closes it).
    func otherEditorTabShows(_ path: String) -> Bool {
        let t = editorTabs
        return t.tabs.enumerated().contains { $0.offset != t.selected && $0.element.panes.contains { $0.path == path } }
    }

    // MARK: The Start Page (P-032)

    /// The recent files the Start Page lists (newest first, no repeats).
    public var startPageRecentFiles: [String] {
        var seen = Set<String>()
        let items = history.items.dropFirst(min(editorTabs.recentsStart, history.items.count))
        return items.reversed().filter { seen.insert($0).inserted && FileManager.default.fileExists(atPath: $0) }
    }

    /// Readies the Start Page's search and focuses its field.
    func prepareStartPage() {
        let s = editorTabs.startPage
        s.query = ""
        s.load(root: session.model.root)
        s.focusCount += 1
    }

    /// Return in the Start Page's field, or a click on a row: opens it.
    public func openStartPageResult(_ index: Int) {
        let s = editorTabs.startPage
        if s.query.trimmingCharacters(in: .whitespaces).isEmpty {
            let recent = startPageRecentFiles
            guard recent.indices.contains(index) else { return }
            open(recent[index])
        } else {
            guard s.results.indices.contains(index) else { return }
            let c = s.results[index]
            open(c.path, line: c.line)
        }
        s.query = ""
    }
}
