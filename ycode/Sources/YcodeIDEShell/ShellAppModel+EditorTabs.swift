import Foundation
import YcodeIDECore

/// The editor tab commands on Linux (B6-TABS, P-063, P-032), by their
/// `CommandTable` actions, as the macOS IDE performs them: File ▸ New ▸ Tab
/// (⌘T), Close Tab (⌘W) while two or more tabs are open, Duplicate Editor
/// Tab, Open in New Tab (⌥⌘O), Navigate ▸ Show Previous / Next Tab
/// (⌘{ / ⌘}), View ▸ Show Editor Tab Bar and Pin Editor Tab (⇧⌘P).
extension ShellAppModel {
    /// The state of an editor tab action (nil: not one of them).
    public func editorTabsMenuState(_ action: String) -> (enabled: Bool, checked: Bool)? {
        guard let w = workspace else {
            return ["newTab:", "duplicateEditorTab:", "openInNewTab:", "showPreviousTab:", "showNextTab:", "toggleEditorTabBar:",
                    "togglePinEditorTab:"].contains(action) ? (false, false) : nil
        }
        let t = w.editorTabs
        if let k = ShellJumpBarMenuRequests.kind(action) {
            return (k == .documentItems ? w.editor != nil : (k == .relatedItems || w.document != nil), false)
        }
        switch action {
        case "newTab:": return (true, false)
        case "duplicateEditorTab:": return (w.document != nil, false)
        case "openInNewTab:": return (w.selectedNavigatorFile != nil || w.document != nil, false)
        case "showPreviousTab:", "showNextTab:": return (t.tabs.count > 1, false)
        case "toggleEditorTabBar:": return (true, t.isBarVisible)
        case "togglePinEditorTab:": return (true, t.selectedTab.isPinned)
        default: return nil
        }
    }

    /// Performs an editor tab action; false when it is not one (or, for
    /// ⌘W, when only one tab is open: the file, then the workspace, close).
    public func performEditorTabsAction(_ action: String) -> Bool {
        guard let w = workspace else { return false }
        if let k = ShellJumpBarMenuRequests.kind(action) {
            w.jumpBarMenuRequests.open(k)
            return true
        }
        switch action {
        case "newTab:": w.newEditorTab()
        case "closeTab:":
            guard w.editorTabs.tabs.count > 1 else { return false }
            w.closeEditorTab(w.editorTabs.selected)
        case "duplicateEditorTab:": w.openInNewEditorTab(w.document?.path)
        case "openInNewTab:": w.openInNewEditorTab(w.selectedNavigatorFile ?? w.document?.path)
        case "showPreviousTab:": w.selectNeighbourEditorTab(forward: false)
        case "showNextTab:": w.selectNeighbourEditorTab(forward: true)
        case "toggleEditorTabBar:": w.toggleEditorTabBar()
        case "togglePinEditorTab:": w.togglePinEditorTab()
        default: return false
        }
        return true
    }
}

extension WorkspaceShellModel {
    /// The file selected in the project navigator, if a file is.
    public var selectedNavigatorFile: String? {
        guard let id = selection, let item = root.find(id: id), item.isFile else { return nil }
        return item.path
    }
}
