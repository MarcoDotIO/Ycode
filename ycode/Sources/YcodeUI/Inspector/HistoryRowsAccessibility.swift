import AppKit

/// The History inspector's rows in the accessibility tree (P-206): a table
/// whose children are rows, each named by its author and subject, as the
/// reference exposes them (not one button per row). A click on a row still
/// selects its commit.
@MainActor
final class HistoryRowsTable: NSStackView {
    init() {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 0
        setAccessibilityElement(true)
        setAccessibilityRole(.table)
        setAccessibilityLabel("History")
        setAccessibilityIdentifier("history.table")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Adds a row: an accessibility row named `label`; its click button is
    /// left out of the tree.
    func addRow(_ row: NSView, label: String, button: NSButton) {
        row.setAccessibilityElement(true)
        row.setAccessibilityRole(.row)
        row.setAccessibilityLabel(label)
        row.setAccessibilityParent(self)
        button.setAccessibilityElement(false)
        addArrangedSubview(row)
    }

    override func accessibilityRows() -> [Any]? { arrangedSubviews }
    override func accessibilityChildren() -> [Any]? { arrangedSubviews }
}
