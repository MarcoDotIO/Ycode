import AppKit
import YcodeIDECore

/// The editor area's capsule tab bar (P-063, P-032; EditorTabBarView.swift):
/// what each tab shows, its tooltip, and the bar's actions.
extension EditorAreaController {
    func configureTabBar() {
        tabBar.onSelect = { [weak self] i in self?.selectTab(i) }
        tabBar.onClose = { [weak self] i in
            guard let self else { return }
            if let onCloseTabRequest { onCloseTabRequest(i) } else { closeTab(at: i) }
        }
        tabBar.onTogglePin = { [weak self] i in
            guard let self, tabs.indices.contains(i) else { return }
            tabs[i].isPinned.toggle()
            reloadTabBar()
        }
    }

    /// What tab `t` shows: its focused editor's file (or the file another
    /// kind of editor shows), a conversation's title, the Start Page, or
    /// nothing ("New Tab").
    func descriptor(of t: Tab) -> EditorTabDescriptor {
        let e = t.focusedEditor
        let content: EditorTabDescriptor.Content
        if let name = t.renameFile {
            content = .rename(name)
        } else if let u = e.fileURL {
            content = .file(u.path)
        } else if let u = e.auxiliaryFile {
            content = .auxiliary(u.path)
        } else if e.emptyView != nil {
            content = .startPage
        } else if let shown = e.pathComponents.last?.0, !shown.isEmpty {
            content = .titled(shown)
        } else {
            content = .empty
        }
        return EditorTabDescriptor(content: content, isPinned: t.isPinned)
    }

    /// The bar's items: each tab's descriptor and, for a file, its rich
    /// tooltip (the name, then the project and groups that hold it).
    var tabItems: [EditorTabBarView.Item] {
        tabs.map { t in
            let d = descriptor(of: t)
            var tip: EditorTabToolTip?
            if let p = d.path {
                let line: String? = groupPath?(URL(fileURLWithPath: p))
                let groups = line.map { $0.components(separatedBy: " \u{203A} ").filter { !$0.isEmpty } } ?? []
                tip = EditorTabToolTip(name: (p as NSString).lastPathComponent, groups: groups)
            }
            return EditorTabBarView.Item(descriptor: d, toolTip: tip)
        }
    }

    /// The × buttons of the tabs, in order (tests).
    public var closeButtons: [NSButton] { tabBar.itemViews.map(\.closeButton) }

    /// Sets the hovered tab (tests; the tab views' tracking areas).
    public func hover(_ i: Int?) { tabBar.hover(i) }

    /// Rename mode's own tab (spec §5): a tab after the current one on the
    /// same file, titled with a pencil and the file's name; its editor hosts
    /// the rename view. Returns the tab's editor.
    @discardableResult
    public func openRenameTab(file: URL?) -> SourceEditorController {
        let e = newTab()
        tab.renameFile = file?.lastPathComponent ?? EditorTabTitles.newTab
        reloadTabBar()
        return e
    }

    /// Closes rename mode's tab (Escape, Cancel or Rename).
    public func closeRenameTab() {
        guard let i = tabs.firstIndex(where: { $0.renameFile != nil }) else { return }
        if tabs.count > 1 { closeTab(at: i) } else { tabs[i].renameFile = nil; reloadTabBar() }
    }

    /// The tab bar view (tests).
    public var tabBarView: EditorTabBarView { tabBar }
}
