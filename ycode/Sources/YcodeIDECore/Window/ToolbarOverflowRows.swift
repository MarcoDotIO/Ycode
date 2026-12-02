import Foundation

/// The "»" menu's rows as the reference lists them (`window-layout.md` §2.1
/// and §2.4), and the editor-mode group's fold (§2): beta 6.
///
/// The reference lists each half of a joined toolbar item as its own row:
/// Hide Navigators and Show Coding Assistant, Run › and Stop, Go Back and
/// Go Forward, New Conversation and Jump to Next Active Conversation,
/// Scheme › and Destination ›. AppKit's toolbar gives one menu entry per
/// toolbar item, so the macOS IDE keeps one entry per pair (its known
/// limitation); the Linux IDE draws its own menu and lists these rows.
extension ToolbarOverflow {
    /// One row of the "»" menu.
    public struct Row: Equatable, Sendable {
        /// What the row does (each IDE maps it to its action or sub-menu).
        public enum Action: String, Sendable {
            case navigators, codingAssistant, run, stop, goBack, goForward, activity, newConversation, nextConversation
            case scheme, destination, issues, addEditor, editorOptions, editorMode
        }
        public var action: Action
        public var title: String
        /// The toolbar's glyph for it ("" for none: Window Title/Activity,
        /// Jump to Next Active Conversation, Scheme and Destination).
        public var symbol: String
        public var hasSubmenu: Bool
        /// Never enabled (Window Title/Activity). Jump to Next Active
        /// Conversation is enabled only while a conversation is active, as
        /// its menu command.
        public var alwaysDisabled = false
    }

    /// The rows of an item that left the toolbar, in toolbar order.
    /// `navigatorShown` and `assistantShown` name the left area's state
    /// (Hide / Show Navigators, Hide / Show Coding Assistant).
    public static func rows(_ item: Item, navigatorShown: Bool, assistantShown: Bool) -> [Row] {
        let left = WorkspaceChrome.leftPanes.symbols, h = WorkspaceChrome.history.symbols, rs = WorkspaceChrome.runStop.symbols
        let navigatorsOn = navigatorShown && !assistantShown
        switch item {
        case .leftPanes:
            return [Row(action: .navigators, title: navigatorsOn ? "Hide Navigators" : "Show Navigators", symbol: left[0], hasSubmenu: false),
                    Row(action: .codingAssistant, title: assistantShown ? "Hide Coding Assistant" : "Show Coding Assistant", symbol: left[1],
                        hasSubmenu: false)]
        case .run:
            return [Row(action: .run, title: "Run", symbol: rs[0], hasSubmenu: true),
                    Row(action: .stop, title: "Stop", symbol: rs[1], hasSubmenu: false)]
        case .history:
            return [Row(action: .goBack, title: "Go Back", symbol: h[0], hasSubmenu: false),
                    Row(action: .goForward, title: "Go Forward", symbol: h[1], hasSubmenu: false)]
        case .activity:
            return [Row(action: .activity, title: entry(.activity).title, symbol: "", hasSubmenu: false, alwaysDisabled: true)]
        case .newConversation:
            return [Row(action: .newConversation, title: "New Conversation", symbol: WorkspaceChrome.newConversation.symbols[0], hasSubmenu: false),
                    Row(action: .nextConversation, title: "Jump to Next Active Conversation", symbol: "", hasSubmenu: false)]
        case .scheme:
            return [Row(action: .scheme, title: "Scheme", symbol: "", hasSubmenu: true),
                    Row(action: .destination, title: "Destination", symbol: "", hasSubmenu: true)]
        case .issues:
            return [Row(action: .issues, title: "Issues", symbol: entry(.issues).symbol, hasSubmenu: true)]
        case .addEditor:
            return [Row(action: .addEditor, title: "Add Editor", symbol: entry(.addEditor).symbol, hasSubmenu: true)]
        case .editorOptions:
            return [Row(action: .editorOptions, title: "Editor Options", symbol: entry(.editorOptions).symbol, hasSubmenu: true)]
        case .editorModes:
            return [Row(action: .editorMode, title: "Editor Mode", symbol: entry(.editorModes).symbol, hasSubmenu: true)]
        case .inspectorToggle:
            return []
        }
    }

    /// The rows for every item in "»", in toolbar order.
    public static func rows(for items: [Item], navigatorShown: Bool, assistantShown: Bool) -> [Row] {
        Item.allCases.filter(items.contains).flatMap { rows($0, navigatorShown: navigatorShown, assistantShown: assistantShown) }
    }

    // MARK: The editor-mode group's fold (§2)

    /// The content section (`contentWidth`) below which the editor-mode
    /// group is one Editor Mode pop-up: b5-obs folds it at 1350 with both
    /// areas shown (1350 − 290 − 260 = 800) and round 12 (b) has it folded
    /// at 1100 with both hidden (795). The group also folds whenever the
    /// toolbar does not fit at its full width, before anything else gives
    /// way (round 12 (a): a long subtitle folded it at 1225–1250).
    public static let editorModesFoldBelow = 800.0

    /// Whether the content section alone folds the group.
    public static func editorModesFold(content: Double) -> Bool { content < editorModesFoldBelow }

    /// The folded pop-up's glyph: the current mode's (nil: no mode on, the
    /// plain editor). Ycode's group has no Editor Only segment; the plain
    /// editor shows a text document (Ycode's choice, the reference's glyph
    /// for it is not in the specs).
    public static func foldedModeSymbol(activeMode: Int?) -> String {
        let s = WorkspaceChrome.editorModes.symbols
        guard let m = activeMode, s.indices.contains(m) else { return editorOnlySymbol }
        return s[m]
    }

    /// The plain editor's glyph in the folded pop-up.
    public static let editorOnlySymbol = "doc.text"
    /// The up/down chevrons after the folded pop-up's glyph.
    public static let foldedChevronSymbol = "chevron.up.chevron.down"
}
