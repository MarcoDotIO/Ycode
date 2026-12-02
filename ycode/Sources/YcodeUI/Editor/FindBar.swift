import AppKit
import YcodeIDECore

/// The bar above the editor (P-079, `FindBarMetrics`): the Find / Replace
/// pop-up, the query field (its magnifier menu: Insert Pattern ▸ and
/// Regular Expression), the result count, the Aa toggle, the match style
/// pop-up, the ‹ › stepper and Done; with Replace a second row: "With",
/// the replacement field, Replace and All. Its rows are pinned to its
/// bottom edge, so while the bar's height grows it slides out from under
/// the jump bar. Return in the query field steps to the next match
/// (Shift-Return the previous); Tab walks the bar (`FindBarControl.tabOrder`).
@MainActor
final class FindBarView: NSView, NSSearchFieldDelegate {
    let modePopUp = FindBarPopUp(frame: .zero, pullsDown: false)
    let queryField = FindBarSearchField()
    let replaceField = FindBarTextField()
    /// The bar's fields' editor: Find menu items reach the editor while a
    /// field has the keyboard (fix round bug 2).
    let fieldEditor = FindBarFieldEditor()
    let countLabel = NSTextField(labelWithString: "")
    let matchCase = FindBarButton(title: "Aa", target: nil, action: nil)
    let matchStyle = FindBarPopUp(frame: .zero, pullsDown: false)
    let stepper = FindBarStepper()
    let done = FindBarButton(title: "Done", target: nil, action: nil)
    let withLabel = NSTextField(labelWithString: "With")
    let replaceOne = FindBarButton(title: "Replace", target: nil, action: nil)
    let replaceAll = FindBarButton(title: "All", target: nil, action: nil)
    let replaceRow = NSStackView()
    let findRow = NSStackView()
    /// The magnifier menu's Regular Expression item.
    let regexItem = NSMenuItem(title: FindBarPattern.regularExpressionTitle, action: nil, keyEquivalent: "")
    /// "+": Insert Pattern's patterns (§9).
    let patternButton = FindBarPopUp(frame: .zero, pullsDown: true)
    /// The magnifier before the mode pop-up, and the pencil before "With" (§9).
    let magnifier = NSImageView()
    let pencil = NSImageView()
    /// The match style chosen (the pop-up also holds Regular Expression).
    private var styleIndex = 0
    /// Text or Regular Expression (the magnifier menu's check item).
    private(set) var isRegularExpression = false
    var onChange: (() -> Void)?
    var onStep: ((Bool) -> Void)?
    var onReplace: ((Bool) -> Void)?
    var onDone: (() -> Void)?
    /// The Find / Replace pop-up was changed (the editor shows or hides
    /// the replace row).
    var onMode: ((Bool) -> Void)?
    /// A Find menu item (`performFindPanelAction:` and its tag) chosen while
    /// one of the bar's fields has the keyboard.
    var onFindPanelAction: ((Int) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        let m = FindBarMetrics.self
        for t in FindBarMode.allCases { modePopUp.addItem(withTitle: t.title) }
        // §9: the four styles, a separator, then Regular Expression.
        for s in FindBarMatchStyle.allCases { matchStyle.addItem(withTitle: s.title) }
        matchStyle.menu?.addItem(.separator())
        regexItem.action = #selector(toggleRegularExpression(_:))
        regexItem.target = self
        matchStyle.menu?.addItem(regexItem)
        patternButton.addItem(withTitle: FindBarPattern.buttonTitle)
        for (i, p) in FindBarPattern.allCases.enumerated() {
            let item = NSMenuItem(title: p.title, action: #selector(insertPattern(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            patternButton.menu?.addItem(item)
        }
        patternButton.toolTip = FindBarPattern.menuTitle
        patternButton.setAccessibilityLabel(FindBarPattern.menuTitle)
        patternButton.setAccessibilityIdentifier("findbar.insertPattern")
        (patternButton.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        magnifier.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)
        pencil.image = NSImage(systemSymbolName: "pencil", accessibilityDescription: nil)
        for g in [magnifier, pencil] {
            g.contentTintColor = .secondaryLabelColor
            g.setAccessibilityElement(false)
        }
        for p in [modePopUp, matchStyle, patternButton] {
            p.controlSize = .small
            p.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            p.target = self
        }
        modePopUp.action = #selector(modeChanged)
        matchStyle.action = #selector(changed)
        queryField.placeholderString = "Find"
        queryField.target = self
        queryField.action = #selector(changed)
        queryField.sendsSearchStringImmediately = true
        replaceField.placeholderString = FindBarPattern.replacementPlaceholder
        // Escape in either field closes the bar (P-003), as Done does; the
        // search field would otherwise only clear its text.
        queryField.delegate = self
        replaceField.delegate = self
        countLabel.textColor = .secondaryLabelColor
        countLabel.font = .systemFont(ofSize: 11)
        countLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        matchCase.setButtonType(.pushOnPushOff)
        matchCase.bezelStyle = .texturedRounded
        matchCase.controlSize = .small
        matchCase.font = .systemFont(ofSize: 11, weight: .medium)
        matchCase.target = self
        matchCase.action = #selector(changed)
        stepper.segmentCount = 2
        stepper.trackingMode = .momentary
        stepper.controlSize = .small
        stepper.segmentStyle = .texturedRounded
        for (i, (symbol, name)) in [("chevron.left", "Previous"), ("chevron.right", "Next")].enumerated() {
            stepper.setImage(NSImage(systemSymbolName: symbol, accessibilityDescription: name), forSegment: i)
            stepper.setWidth(22, forSegment: i)
            stepper.setToolTip(name == "Previous" ? "Find Previous" : "Find Next", forSegment: i)
        }
        stepper.target = self
        stepper.action = #selector(stepped)
        done.controlSize = .small
        done.target = self
        done.action = #selector(doneClicked)
        for (b, a) in [(replaceOne, #selector(replaceOneClicked)), (replaceAll, #selector(replaceAllClicked))] {
            b.controlSize = .small
            b.target = self
            b.action = a
        }
        withLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        withLabel.textColor = .secondaryLabelColor
        withLabel.alignment = .right
        for (v, c) in [(modePopUp, FindBarControl.mode), (queryField, .query), (matchCase, .matchCase), (matchStyle, .matchStyle),
                       (stepper, .stepper), (done, .done), (replaceField, .replacement), (replaceOne, .replaceOne),
                       (replaceAll, .replaceAll)] as [(NSView, FindBarControl)] {
            v.setAccessibilityLabel(c.label)
            v.setAccessibilityIdentifier("findbar.\(c.rawValue)")
        }
        // §9: magnifier, Find ▾, the field (the count inside it, at its
        // right), +, Aa, Contains ▾, ‹ ›, Done; Replace: pencil, With, the
        // field ("Text"), then Replace and All at the right.
        findRow.setViews([magnifier, modePopUp, queryField, patternButton, matchCase, matchStyle, stepper, done], in: .leading)
        replaceRow.setViews([pencil, withLabel, replaceField], in: .leading)
        replaceRow.setViews([replaceOne, replaceAll], in: .trailing)
        countLabel.alignment = .right
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        for (row, h) in [(findRow, m.findRowHeight), (replaceRow, m.replaceRowHeight)] {
            row.spacing = CGFloat(m.spacing)
            row.alignment = .centerY
            row.edgeInsets = NSEdgeInsets(top: 0, left: CGFloat(m.horizontalInset), bottom: 0, right: CGFloat(m.horizontalInset))
            row.translatesAutoresizingMaskIntoConstraints = false
            row.heightAnchor.constraint(equalToConstant: CGFloat(h)).isActive = true
            row.setHuggingPriority(.defaultLow, for: .horizontal)
            addSubview(row)
        }
        // Both rows hang from the bar's bottom edge: the bar grows down
        // from the jump bar and its contents come into view with it.
        let bottom = replaceRow.bottomAnchor.constraint(equalTo: bottomAnchor)
        findBottomWithoutReplace = findRow.bottomAnchor.constraint(equalTo: bottomAnchor)
        findAboveReplace = findRow.bottomAnchor.constraint(equalTo: replaceRow.topAnchor)
        clipsToBounds = true
        addSubview(countLabel)
        // Below the window's split-view holding priorities: the Replace row
        // reaches the bar's edge when it can, but its content never sets the
        // editor's minimum width (at .defaultHigh it held each pane at
        // ≈ 437 points, so a narrower window squeezed the navigator and the
        // inspector instead of the editor).
        let replaceSpan = replaceRow.trailingAnchor.constraint(equalTo: trailingAnchor)
        replaceSpan.priority = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.defaultLow.rawValue - 1)
        NSLayoutConstraint.activate([
            bottom, findAboveReplace!, replaceSpan,
            // Inside the search field, right-aligned before its clear button.
            countLabel.trailingAnchor.constraint(equalTo: queryField.trailingAnchor, constant: -24),
            countLabel.centerYAnchor.constraint(equalTo: queryField.centerYAnchor),
            findRow.leadingAnchor.constraint(equalTo: leadingAnchor), replaceRow.leadingAnchor.constraint(equalTo: leadingAnchor),
            modePopUp.widthAnchor.constraint(equalToConstant: CGFloat(m.modeColumnWidth)),
            withLabel.widthAnchor.constraint(equalToConstant: CGFloat(m.modeColumnWidth) - 22),
            pencil.widthAnchor.constraint(equalToConstant: 16), magnifier.widthAnchor.constraint(equalToConstant: 16),
            queryField.widthAnchor.constraint(greaterThanOrEqualToConstant: CGFloat(m.fieldMinimumWidth)),
            replaceField.widthAnchor.constraint(equalTo: queryField.widthAnchor),
        ])
        // Narrow editors (splits) clip the bar instead of growing.
        for row in [findRow, replaceRow] {
            let fit = row.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor)
            fit.priority = .defaultLow
            fit.isActive = true
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Find Bar")
        setAccessibilityIdentifier("findbar")
        chainKeyViews(replace: false)
    }

    private var findBottomWithoutReplace: NSLayoutConstraint?
    private var findAboveReplace: NSLayoutConstraint?

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }

    // MARK: State

    /// Shows or hides the replace row (and sets the mode pop-up).
    func setReplace(_ replace: Bool) {
        modePopUp.selectItem(at: replace ? FindBarMode.replace.rawValue : FindBarMode.find.rawValue)
        replaceRow.isHidden = !replace
        findAboveReplace?.isActive = replace
        findBottomWithoutReplace?.isActive = !replace
        chainKeyViews(replace: replace)
    }

    var showsReplace: Bool { !replaceRow.isHidden }

    var options: WorkspaceSearch.Options {
        get {
            let style = FindBarMatchStyle(rawValue: styleIndex) ?? .contains
            return style.applied(to: WorkspaceSearch.Options(regularExpression: isRegularExpression, ignoreCase: matchCase.state != .on))
        }
        set {
            isRegularExpression = newValue.regularExpression
            regexItem.state = isRegularExpression ? .on : .off
            matchCase.state = newValue.ignoreCase ? .off : .on
            styleIndex = FindBarMatchStyle(newValue).rawValue
            matchStyle.selectItem(at: styleIndex)
        }
    }

    /// The count beside the field ("48 matches").
    func showCount(query: String, matches: Int) { countLabel.stringValue = FindBarCount.text(query: query, matches: matches) }

    // MARK: Insert Pattern

    @objc func insertPattern(_ item: NSMenuItem) {
        insert(FindBarPattern.allCases[max(0, min(item.tag, FindBarPattern.allCases.count - 1))])
    }

    /// Inserts `p` at the field's insertion point (its end when the field
    /// is not being edited); Regular Expression turns on.
    func insert(_ p: FindBarPattern) {
        let editor = queryField.currentEditor()
        let at = editor?.selectedRange.location ?? (queryField.stringValue as NSString).length
        let r = FindBarPattern.insert(p, into: queryField.stringValue, at: at, wasRegularExpression: isRegularExpression)
        queryField.stringValue = r.query
        var o = options
        o.regularExpression = true
        options = o
        editor?.selectedRange = NSRange(location: r.caret, length: 0)
        changed()
    }

    @objc func toggleRegularExpression(_ item: NSMenuItem) {
        var o = options
        o.regularExpression.toggle()
        options = o
        matchStyle.selectItem(at: styleIndex)
        onChange?()
    }

    // MARK: Keys

    /// Return steps (Shift-Return backwards), Escape closes, Tab and
    /// Shift-Tab walk the bar.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.cancelOperation(_:)):
            onDone?()
        case #selector(NSResponder.insertNewline(_:)) where control === queryField:
            onStep?(!(NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false))
        case #selector(NSResponder.insertNewline(_:)) where control === replaceField:
            onReplace?(false)
        case #selector(NSResponder.insertTab(_:)):
            focus(control === queryField ? FindBarControl.query.next(replace: showsReplace) : FindBarControl.replacement.next(replace: showsReplace))
        case #selector(NSResponder.insertBacktab(_:)):
            focus(control === queryField ? FindBarControl.query.next(replace: showsReplace, backward: true)
                : FindBarControl.replacement.next(replace: showsReplace, backward: true))
        default:
            return false
        }
        return true
    }

    /// Escape with one of the bar's other controls focused.
    override func cancelOperation(_ sender: Any?) { onDone?() }

    /// The view of a control.
    func view(for c: FindBarControl) -> NSView {
        switch c {
        case .mode: modePopUp
        case .query: queryField
        case .matchCase: matchCase
        case .matchStyle: matchStyle
        case .stepper: stepper
        case .done: done
        case .replacement: replaceField
        case .replaceOne: replaceOne
        case .replaceAll: replaceAll
        }
    }

    /// Gives `c` the keyboard.
    func focus(_ c: FindBarControl) { window?.makeFirstResponder(view(for: c)) }

    /// The key-view loop in Tab's order.
    private func chainKeyViews(replace: Bool) {
        let order = FindBarControl.tabOrder(replace: replace).map(view(for:))
        for (i, v) in order.enumerated() { v.nextKeyView = order[(i + 1) % order.count] }
    }

    // MARK: Actions

    @objc func changed() {
        // The style pop-up's Regular Expression item toggles; the style stays.
        if matchStyle.indexOfSelectedItem < FindBarMatchStyle.allCases.count {
            styleIndex = matchStyle.indexOfSelectedItem
        } else {
            matchStyle.selectItem(at: styleIndex)
        }
        onChange?()
    }
    @objc func modeChanged() { onMode?(modePopUp.indexOfSelectedItem == FindBarMode.replace.rawValue) }
    @objc func stepped() { onStep?(stepper.selectedSegment == 1) }
    @objc func doneClicked() { onDone?() }
    @objc func replaceOneClicked() { onReplace?(false) }
    @objc func replaceAllClicked() { onReplace?(true) }
}

/// A bar button that takes the keyboard whatever the system's keyboard
/// navigation setting (Tab walks the whole bar, P-079), Escape closing the
/// bar from it.
@MainActor
final class FindBarButton: NSButton {
    override var canBecomeKeyView: Bool { true }
    override var acceptsFirstResponder: Bool { true }
}

/// A bar pop-up that Tab reaches (see `FindBarButton`).
@MainActor
final class FindBarPopUp: NSPopUpButton {
    override var canBecomeKeyView: Bool { true }
    override var acceptsFirstResponder: Bool { true }
}

/// The ‹ › stepper, reached by Tab (see `FindBarButton`).
@MainActor
final class FindBarStepper: NSSegmentedControl {
    override var canBecomeKeyView: Bool { true }
    override var acceptsFirstResponder: Bool { true }
}

/// The find bar's field editor (fix round bug 2): a window's shared field
/// editor is an `NSTextView`, which answers `performFindPanelAction:` itself
/// and disables it (it has no find bar of its own), so with the query field
/// focused (after ⌘F) Find ▸ Find and Replace… (⌥⌘F) was disabled and did
/// nothing. This one hands the Find menu's items to the editor's bar.
@MainActor
final class FindBarFieldEditor: NSTextView {
    init() {
        super.init(frame: .zero)
        isFieldEditor = true
    }

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        isFieldEditor = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The bar whose field this editor is editing.
    var bar: FindBarView? {
        var v = delegate as? NSView
        while let x = v, !(x is FindBarView) { v = x.superview }
        return v as? FindBarView
    }

    override func performFindPanelAction(_ sender: Any?) {
        guard let bar else { return super.performFindPanelAction(sender) }
        bar.onFindPanelAction?((sender as? NSMenuItem)?.tag ?? (sender as? NSControl)?.tag ?? 1)
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(NSTextView.performFindPanelAction(_:)), bar != nil { return true }
        return super.validateMenuItem(item)
    }
}

/// The query field, edited by its bar's `FindBarFieldEditor`.
@MainActor
final class FindBarSearchField: NSSearchField {
    override class var cellClass: AnyClass? {
        get { FindBarSearchFieldCell.self }
        set { _ = newValue }
    }
}

/// The replacement field, edited by its bar's `FindBarFieldEditor`.
@MainActor
final class FindBarTextField: NSTextField {
    override class var cellClass: AnyClass? {
        get { FindBarTextFieldCell.self }
        set { _ = newValue }
    }
}

@MainActor
final class FindBarSearchFieldCell: NSSearchFieldCell {
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        FindBarView.enclosing(controlView)?.fieldEditor ?? super.fieldEditor(for: controlView)
    }
}

@MainActor
final class FindBarTextFieldCell: NSTextFieldCell {
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        FindBarView.enclosing(controlView)?.fieldEditor ?? super.fieldEditor(for: controlView)
    }
}

extension FindBarView {
    /// The bar a view is in.
    static func enclosing(_ v: NSView) -> FindBarView? {
        var x: NSView? = v
        while let y = x, !(y is FindBarView) { x = y.superview }
        return x as? FindBarView
    }
}
