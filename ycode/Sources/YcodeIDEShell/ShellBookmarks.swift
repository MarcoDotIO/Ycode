import Foundation
import Observation
import YcodeIDECore

/// The Bookmark navigator of the Linux IDE (⌘3; P-050, owner decision 13:
/// Bookmarks on both IDEs). The bookmarks are the shared `BookmarkStore`'s
/// (`navigators.md` §Bookmarks), saved where the macOS IDE saves them, so
/// both IDEs list the same ones. Rows as the macOS navigator draws them
/// (`NavigatorAreaController.setBookmarks`): one per file (its name),
/// then each bookmark ("label — line N"), a done bookmark with a check at
/// the row's end; Show Only Incomplete Items hides the done ones.
@MainActor
@Observable
public final class ShellBookmarksModel {
    /// Every bookmark, in the store's order (by file, then line).
    public private(set) var all: [Bookmark] = []
    /// The selected row's id.
    public var selection: String?
    /// File rows the user collapsed (every file row starts open, as on macOS).
    public private(set) var collapsed: Set<String> = []
    @ObservationIgnored private var store: BookmarkStore?

    public init() {}

    /// Reads the workspace's bookmarks (the window does this once).
    func attach(containerURL: URL, isPackage: Bool) {
        let s = BookmarkStore(containerURL: containerURL, isPackage: isPackage)
        s.onChange = { [weak self, weak s] in if let s { self?.all = s.all } }
        store = s
        all = s.all
    }

    public func add(_ b: Bookmark) { store?.add(b) }
    public func remove(_ b: Bookmark) { store?.remove(b) }
    /// The row menu's Mark as Done / Mark as Not Done.
    public func setDone(_ b: Bookmark, _ done: Bool) { store?.setDone(b, done) }

    public func next(from file: String, line: Int, backward: Bool, workspace: Bool) -> Bookmark? {
        store?.next(from: file, line: line, backward: backward, workspace: workspace)
    }

    public func setExpanded(_ id: String, _ on: Bool) {
        if on { collapsed.remove(id) } else { collapsed.insert(id) }
    }

    /// The row menu's title for a bookmark (the macOS `bookmarkMenuItems`).
    public static func doneTitle(_ b: Bookmark) -> String { b.done == true ? "Mark as Not Done" : "Mark as Done" }

    /// A bookmark row's id: its file and line ("#file" for a file bookmark).
    public static func id(_ b: Bookmark) -> String { "\(b.file)#\(b.line.map(String.init) ?? "file")" }

    /// The bookmark a row stands for (nil for a file row).
    public func bookmark(_ id: String) -> Bookmark? { all.first { Self.id($0) == id } }

    /// The rows, by file then bookmark; `incompleteOnly` hides done ones.
    public func rows(incompleteOnly: Bool) -> [OutlineRow] {
        let shown = incompleteOnly ? all.filter { $0.done != true } : all
        let byFile = Dictionary(grouping: shown, by: \.file)
        let lines = Preferences.shared.bookmarkNavigatorDetail
        var out: [OutlineRow] = []
        for file in byFile.keys.sorted() {
            let open = !collapsed.contains(file)
            out.append(OutlineRow(id: file, level: 0, title: (file as NSString).lastPathComponent, symbol: WorkspaceChrome.fileSymbol(file),
                                  tint: .accent, isExpandable: true, isExpanded: open, opens: byFile[file]!.contains { $0.line == nil }))
            guard open else { continue }
            for b in byFile[file]! {
                var r = OutlineRow(id: Self.id(b), level: 1, title: b.line.map { "\(b.label) — line \($0)" } ?? b.label, symbol: "bookmark.fill",
                                   tint: .accent, lineLimit: lines, opens: true)
                if b.done == true {
                    r.trailingSymbol = "checkmark.circle.fill"
                    r.trailingTint = .secondary
                }
                out.append(r)
            }
        }
        return out
    }

    /// The empty state's lines (`NavigatorBars.specs[2]`).
    public static var emptyState: [String] { NavigatorBars.specs[ShellNavigator.bookmarks.selectorIndex].emptyState }
}

/// The bookmark commands (Edit ▸ Add Line / File Bookmark, Navigate ▸ Jump
/// to Next / Previous Bookmark, the navigator's rows), as the macOS
/// window's (`Bookmarks+Window.swift`).
extension WorkspaceShellModel {
    /// The Bookmark navigator's Show Only Incomplete Items toggle.
    public var bookmarksIncompleteOnly: Bool { isFilterToggleOn(0, navigator: ShellNavigator.bookmarks.selectorIndex) }

    /// The Bookmark navigator's rows as drawn: the toggle, then the filter.
    public var bookmarkRows: [OutlineRow] {
        filtered(bookmarks.rows(incompleteOnly: bookmarksIncompleteOnly), navigator: ShellNavigator.bookmarks.selectorIndex)
    }

    /// The trimmed text of a 1-based line of the focused editor.
    func bookmarkLineText(_ line: Int) -> String {
        guard let b = editor?.buffer, line >= 1, line <= b.lineCount else { return "" }
        return b.document.lineText(line - 1).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Edit ▸ Add Line Bookmark (⌃⌘'): the caret's line, labelled with its text.
    @discardableResult
    public func addLineBookmark() -> Bookmark? {
        guard let path = document?.path, let b = editor?.buffer else { return nil }
        let line = b.caretLine + 1
        let text = bookmarkLineText(line)
        let mark = Bookmark(file: path, line: line, label: text.isEmpty ? "Line \(line)" : text)
        bookmarks.add(mark)
        return mark
    }

    /// Edit ▸ Add File Bookmark (⌃⇧⌘'): the focused file, labelled with its name.
    @discardableResult
    public func addFileBookmark() -> Bookmark? {
        guard let path = document?.path else { return nil }
        let mark = Bookmark(file: path, line: nil, label: (path as NSString).lastPathComponent)
        bookmarks.add(mark)
        return mark
    }

    /// Navigate ▸ Jump to Next / Previous Bookmark (In Workspace).
    @discardableResult
    public func jumpBookmark(backward: Bool, workspace: Bool) -> Bookmark? {
        guard let path = document?.path ?? bookmarks.all.first?.file,
              let b = bookmarks.next(from: path, line: document == nil ? 0 : (editor?.buffer.caretLine ?? 0) + 1, backward: backward,
                                     workspace: workspace) else { return nil }
        open(b.file, line: b.line)
        return b
    }

    /// A Bookmark navigator row was chosen: a bookmark opens its line; a
    /// file row with a file bookmark opens the file.
    public func openBookmarkRow(_ id: String) {
        bookmarks.selection = id
        if let b = bookmarks.bookmark(id) {
            open(b.file, line: b.line)
        } else if bookmarks.all.contains(where: { $0.file == id && $0.line == nil }) {
            open(id)
        }
    }

    /// The bookmark menu items' state, by their `CommandTable` action.
    func bookmarkActionState(_ action: String) -> Bool? {
        switch action {
        case "bookmarkLine:", "bookmarkFile:": document != nil && editor != nil
        case "jumpToNextBookmark:", "jumpToPreviousBookmark:", "jumpToNextBookmarkInWorkspace:", "jumpToPreviousBookmarkInWorkspace:":
            !bookmarks.all.isEmpty
        default: nil
        }
    }

    /// Performs a bookmark menu item; false when the action is not one.
    func performBookmarkAction(_ action: String) -> Bool {
        switch action {
        case "bookmarkLine:": addLineBookmark()
        case "bookmarkFile:": addFileBookmark()
        case "jumpToNextBookmark:": jumpBookmark(backward: false, workspace: false)
        case "jumpToPreviousBookmark:": jumpBookmark(backward: true, workspace: false)
        case "jumpToNextBookmarkInWorkspace:": jumpBookmark(backward: false, workspace: true)
        case "jumpToPreviousBookmarkInWorkspace:": jumpBookmark(backward: true, workspace: true)
        default: return false
        }
        return true
    }
}
