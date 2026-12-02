import Foundation
import YcodeEditorKit

/// Editor ▸ Code Folding on Linux (beta 6, B6-TEXT; `parity-inventory.md`
/// P-060): the menu's selectors, performed by the focused editor's view
/// state (the Linux editor's controller adopts `EditorFoldingTarget`).
public protocol EditorFoldingTarget: AnyObject {
    /// Performs a Code Folding selector ("fold:", "unfoldAll:", …); false
    /// when it is not one.
    @MainActor func performFolding(_ selector: String) -> Bool
}

public enum EditorFoldingCommands {
    /// The Code Folding submenu's selectors, as `EditorMenu` lists them.
    public static let selectors: [String] = [
        "fold:", "unfold:", "unfoldAll:", "foldMethodsAndFunctions:", "unfoldMethodsAndFunctions:",
        "foldCommentBlocks:", "unfoldCommentBlocks:",
    ]
}

extension WorkspaceShellModel {
    /// Performs a Code Folding selector in the focused editor; false when
    /// no source editor is open.
    @discardableResult
    public func performFolding(_ selector: String) -> Bool {
        guard let target = editor?.viewState as? EditorFoldingTarget else { return false }
        return target.performFolding(selector)
    }

    /// Whether Code Folding's items are enabled: a source editor is open.
    public var canFold: Bool { editor?.viewState is EditorFoldingTarget }
}
