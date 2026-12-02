import AppKit
import YcodeIDECore

/// The document-items menu with its filter field (P-074, `editor-depth-observed.md`
/// §7): a field at the menu's top with a magnifier, the typed text and a
/// clear button, which takes the keyboard when the menu opens; typing
/// narrows the rows (`JumpBarSegmentMenus.filtered`). ⌃6 and the symbol
/// segment open it.
@MainActor
final class JumpBarFilterMenu: NSObject, NSMenuDelegate, NSSearchFieldDelegate {
    let menu: NSMenu
    let field = NSSearchField()
    let rows: [JumpBarMenuItem]
    let target: JumpBarMenuTarget
    /// The query the rows were last narrowed to (tests).
    private(set) var query = ""

    init(rows: [JumpBarMenuItem], target: JumpBarMenuTarget) {
        self.rows = rows
        self.target = target
        menu = NSMenu(title: "Document Items")
        super.init()
        menu.autoenablesItems = false
        menu.delegate = self
        field.placeholderString = JumpBarSegmentMenus.filterPlaceholder
        field.delegate = self
        field.sendsSearchStringImmediately = true
        field.font = .menuFont(ofSize: 0)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 30))
        field.frame = NSRect(x: 10, y: 4, width: 240, height: 22)
        field.autoresizingMask = [.width]
        box.autoresizingMask = [.width]
        box.addSubview(field)
        let fieldItem = NSMenuItem()
        fieldItem.view = box
        fieldItem.identifier = NSUserInterfaceItemIdentifier("jump-bar-filter")
        menu.addItem(fieldItem)
        menu.addItem(.separator())
        fill(rows)
    }

    /// The rows after the field.
    private func fill(_ items: [JumpBarMenuItem]) {
        while menu.items.count > 2 { menu.removeItem(at: 2) }
        for i in items { menu.addItem(JumpBarMenuBuilder.menuItem(i, target: target)) }
    }

    /// Narrows the rows to `q` (the field's text).
    func filter(_ q: String) {
        query = q
        fill(JumpBarSegmentMenus.filtered(rows, query: q))
    }

    /// The rows shown now (tests): their titles.
    var shownTitles: [String] { menu.items.dropFirst(2).map(\.title) }

    func controlTextDidChange(_ obj: Notification) { filter(field.stringValue) }

    func menuWillOpen(_ menu: NSMenu) {
        DispatchQueue.main.async { [field] in field.window?.makeFirstResponder(field) }
    }
}
