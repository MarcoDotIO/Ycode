import AppKit
import YcodeIDECore
import YcodeLanguage

/// The status bar's "Line: N  Col: N" (or "3 selected ranges") follows the
/// focused editor only (beta 6 fix round 3). Every editor of the window
/// reports its selection changes, also an editor in another pane or tab:
/// a change mirrored from the pane being typed in, a reload, a rename's
/// edits. Those used to overwrite the label with their own caret (Line: 1
/// Col: 1 while the caret was on line 34); a focus change now shows the
/// newly focused editor's position.
extension WorkspaceWindowController {
    /// Shows `e`'s caret position when `e` is the focused editor.
    func showCaretPosition(of e: SourceEditorController?, _ p: Position) {
        guard let e, e === editor else { return }
        // An editor showing another view (an image) has no position.
        let text = e.auxiliary == nil && e.fileURL != nil
        debugArea.setPosition(line: text ? p.line + 1 : 0, column: p.character + 1)
        // Several insertion points: "3 selected ranges" (P-061).
        if text, e.selectionCount > 1 { debugArea.positionLabel.stringValue = e.positionText }
    }

    /// The focused editor's position (after a focus or tab change).
    func showFocusedCaretPosition() { showCaretPosition(of: editor, editor.caretPosition) }
}
