import Foundation
import SwiftUI
import YcodeIDECore
import YcodeIDEShell

/// The Bookmark navigator (⌘3; P-050, owner decision 13): the workspace's
/// bookmarks by file (`ShellBookmarksModel`), drawn by the navigators'
/// outline as the macOS navigator draws them. Choosing a bookmark opens its
/// line; its context menu marks it done or not done. Without bookmarks:
/// "No Bookmarks" and how to add one (`NavigatorBars.specs[2]`).
struct BookmarkNavigator: View {
    @Bindable var model: WorkspaceShellModel

    var body: some View {
        let b = model.bookmarks
        let rows = model.bookmarkRows
        if b.all.isEmpty {
            EmptyNavigator(lines: ShellBookmarksModel.emptyState)
                .shellTarget("bookmarks empty")
        } else {
            NavigatorOutline(rows: rows, selection: b.selection,
                             select: { model.openBookmarkRow($0) },
                             toggle: { b.setExpanded($0, $1) }, target: "bookmark navigator",
                             rowMenu: { row in
                                 guard let mark = b.bookmark(row.id) else { return [] }
                                 return [NavigatorRowMenuItem(title: ShellBookmarksModel.doneTitle(mark)) { b.setDone(mark, mark.done != true) }]
                             })
        }
    }
}

/// The Bookmark navigator's "…" menu (P-040): Bookmark File and Bookmark
/// Line, as the macOS navigator's action menu lists them.
struct BookmarkAddMenuItems: View {
    var model: WorkspaceShellModel

    var body: some View {
        let on = model.document != nil && model.editor != nil
        Button("Bookmark File") { model.addFileBookmark() }.disabled(!on)
        Button("Bookmark Line") { model.addLineBookmark() }.disabled(!on)
    }
}
