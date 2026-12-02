import Foundation
import Observation
import YcodeIDECore
import YcodeSyntax

/// The jump bar's menus on Linux (P-074, P-075, P-076), from the same
/// shared rows as the macOS IDE (`JumpBarSegmentMenus`, `RelatedItemsMenu`):
/// each path segment's menu, the symbol segment's outline with MARK
/// sections and kind tiles, and Related Items.
/// View ▸ Editor's jump-bar menus from the keyboard on Linux (⌃1 Related
/// Items, ⌃4 the project's level, ⌃5 the file's group, ⌃6 the document
/// items): the focused jump bar opens the segment's menu as a click does
/// (OpenViews' `MenuTrigger`). ⌃2 and ⌃3 (history) have no segment on
/// Linux and stay disabled.
@MainActor
@Observable
public final class ShellJumpBarMenuRequests {
    public enum Kind: Sendable, Equatable { case relatedItems, topLevelItems, groupFiles, documentItems }

    /// The last request and its serial (each command is a new one).
    public private(set) var last: (kind: Kind, serial: Int)?
    /// The document-items list's filter (§7): what its field holds.
    public var documentItemsQuery = ""

    public init() {}

    public func open(_ kind: Kind) { last = (kind, (last?.serial ?? 0) + 1) }

    /// The command's kind, by its `CommandTable` action.
    public nonisolated static func kind(_ action: String) -> Kind? {
        switch action {
        case "showRelatedItemsMenu:": .relatedItems
        case "showTopLevelItemsMenu:": .topLevelItems
        case "showGroupFilesMenu:": .groupFiles
        case "showDocumentItemsMenu:": .documentItems
        default: nil
        }
    }
}

extension WorkspaceShellModel {
    /// The menu of path segment `index` (0 is the project) of the file at `path`.
    public func jumpBarSegmentMenu(_ index: Int, path: String) -> [JumpBarMenuItem] {
        JumpBarSegmentMenus.menu(segment: index, path: path, root: session.model.root)
    }

    /// The symbol segment's rows: the open file's outline, its MARK
    /// sections, each declaration's tile and name with argument labels.
    public var symbolMenuItems: [JumpBarMenuItem] {
        let f = languageFeatures
        guard let d = editor else { return [.noItems] }
        let lang = SourceTokenizer.Language(fileName: (d.path as NSString).lastPathComponent)
        return JumpBarSegmentMenus.symbolMenu(f.documentSymbols, marks: lang.isCode ? SourceMark.marks(in: d.buffer.text) : [], current: f.caretSymbol)
    }

    /// The jump bar's symbol component: the declaration at the insertion
    /// point with its argument labels, or "No Selection".
    public var caretSymbolTitle: String { languageFeatures.caretSymbol?.displayName ?? WorkspaceChrome.jumpBarNoSymbol }

    /// The caret declaration's kind tile (nil outside one).
    public var caretSymbolTile: SymbolTile? {
        guard let s = languageFeatures.caretSymbol else { return nil }
        return SymbolTile(kind: s.kind, isMember: !languageFeatures.documentSymbols.contains(s))
    }

    /// Related Items for the focused file.
    public var relatedItems: [JumpBarMenuItem] {
        let current = document?.path
        let local: Set<String> = ["M", "A", "R", "C"]
        let modified = sourceControl.badges.filter { local.contains($0.value) }.map(\.key).sorted {
            ($0 as NSString).lastPathComponent.localizedStandardCompare(($1 as NSString).lastPathComponent) == .orderedAscending
        }
        let files = root.allFiles.compactMap(\.path)
        return RelatedItemsMenu.items(recent: startPageRecentFiles, modified: modified,
                                      counterparts: current.map { Counterparts.of($0, in: files) } ?? [], current: current)
    }

    /// Runs a jump-bar menu row's action.
    public func performJumpBarAction(_ a: JumpBarMenuItem.Action) {
        switch a {
        case .none: break
        case .open(let path, let line): open(path, line: line)
        case .line(let line):
            guard let path = document?.path else { return }
            open(path, line: line)
            updateCaretSymbol()
        case .clearRecentFiles: clearHistory()
        case .setRecentFilesLimit(let n): RelatedItemsMenu.recentLimit = n
        }
    }

    /// Related Items ▸ Recent Files ▸ Clear Menu: the files opened so far
    /// leave the list (Go Back keeps them).
    func clearHistory() { editorTabs.recentsStart = history.items.count }
}

extension WorkspaceShellModel {
    /// The navigator's source control letters (P-069): git's, and "M" on a
    /// file with unsaved changes in a repository as soon as it is edited
    /// (git's own letter is read again once the file is written).
    public var navigatorBadges: [String: String] {
        var b = sourceControl.badges
        guard sourceControl.repository != nil else { return b }
        for p in editedPaths where b[p] == nil { b[p] = EditedState.modifiedBadge }
        return b
    }
}
