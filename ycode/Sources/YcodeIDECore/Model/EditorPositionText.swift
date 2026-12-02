import Foundation

/// The insertion point's position in the window's status bar (debug bar,
/// right): "Line: 12  Col: 8", or, with several selections or insertion
/// points, "3 selected ranges" (P-061, `specs/ide/parity-inventory.md`).
/// Both IDEs draw this text.
public enum EditorPositionText {
    public static func text(line: Int, column: Int, selections: Int) -> String {
        selections > 1 ? "\(selections) selected ranges" : "Line: \(line)  Col: \(column)"
    }
}
