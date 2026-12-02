import AppKit
import YcodeIDECore

/// Refactor ▸ Rename… as a mode over the editor area (P-085, `RenameMode`):
/// a bar with the new name, the scope toggles All (n) / Code / File Names /
/// Comments / Strings / Other with their counts, Cancel and Rename; under it
/// the excerpts of every file with an included occurrence, each occurrence
/// shown with the new name on a tint. Return renames, Escape cancels.
@MainActor
public final class RenameModeView: NSView, NSTextFieldDelegate {
    public private(set) var mode: RenameMode
    public let nameField = NSTextField()
    public private(set) var allToggle = NSButton(title: "", target: nil, action: nil)
    public private(set) var scopeToggles: [RenameMode.Scope: NSButton] = [:]
    public let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    public let renameButton = NSButton(title: "Rename", target: nil, action: nil)
    let scroll = NSScrollView()
    let excerptsStack = RenameExcerptStack()
    var onCancel: (() -> Void)?
    var onRename: ((RenameMode) -> Void)?

    public init(mode: RenameMode) {
        self.mode = mode
        super.init(frame: .zero)
        clipsToBounds = true
        let m = RenameModeMetrics.self
        nameField.stringValue = mode.newName
        nameField.placeholderString = mode.oldName
        nameField.delegate = self
        nameField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        // In place (§5): borderless, outlined in blue, sized to the name.
        nameField.isBordered = false
        nameField.drawsBackground = false
        nameField.focusRingType = .none
        nameField.wantsLayer = true
        nameField.layer?.borderColor = NSColor.controlAccentColor.cgColor
        nameField.layer?.borderWidth = 1.5
        nameField.layer?.cornerRadius = 3
        // Fix round 3: as wide as the name plus a small margin, growing as
        // it is typed (the stack view had stretched it to ≈ 400 pt).
        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.setContentHuggingPriority(.required, for: .horizontal)
        nameWidth = nameField.widthAnchor.constraint(equalToConstant: 40)
        nameWidth?.isActive = true
        fitNameField()
        nameField.setAccessibilityIdentifier("rename.name")
        nameField.setAccessibilityLabel("New Name")
        allToggle = toggle(id: "rename.scope.all", action: #selector(toggleAll))
        var toggles: [NSView] = [allToggle]
        for s in RenameMode.Scope.allCases {
            let b = toggle(id: "rename.scope.\(s)", action: #selector(toggleScope(_:)))
            b.tag = s.rawValue
            scopeToggles[s] = b
            toggles.append(b)
        }
        cancelButton.target = self
        cancelButton.action = #selector(cancel)
        cancelButton.keyEquivalent = "\u{1b}"
        renameButton.target = self
        renameButton.action = #selector(rename)
        renameButton.keyEquivalent = "\r"
        renameButton.bezelColor = .controlAccentColor
        for b in [cancelButton, renameButton] { b.controlSize = .regular }
        let bar = NSStackView(views: toggles + [NSView(), cancelButton, renameButton])
        bar.spacing = 6
        bar.edgeInsets = NSEdgeInsets(top: 0, left: CGFloat(m.sideInset), bottom: 0, right: CGFloat(m.sideInset))
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.setAccessibilityIdentifier("rename.bar")
        // §5: the jump bar reads "Rename › No Selection"; the name is typed
        // in place in the excerpts (`nameField` sits in the active line).
        let crumb = NSTextField(labelWithString: RenameModeMetrics.jumpBarTitle)
        crumb.font = .systemFont(ofSize: 11)
        crumb.textColor = .secondaryLabelColor
        crumb.setAccessibilityIdentifier("rename.jumpbar")
        let nameRow = NSStackView(views: [crumb, NSView()])
        nameRow.spacing = 8
        nameRow.edgeInsets = bar.edgeInsets
        nameRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(nameRow)
        let rule = NSBox()
        rule.boxType = .separator
        rule.translatesAutoresizingMaskIntoConstraints = false
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = excerptsStack
        scroll.translatesAutoresizingMaskIntoConstraints = false
        excerptsStack.translatesAutoresizingMaskIntoConstraints = false
        excerptsStack.onToggleFile = { [weak self] path in self?.mode.toggleFile(path); self?.refresh() }
        excerptsStack.onToggleCollapsed = { [weak self] path in self?.mode.toggleCollapsed(path); self?.refresh() }
        for v in [bar, rule, scroll] as [NSView] { addSubview(v) }
        NSLayoutConstraint.activate([
            nameRow.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor), nameRow.leadingAnchor.constraint(equalTo: leadingAnchor),
            nameRow.trailingAnchor.constraint(equalTo: trailingAnchor), nameRow.heightAnchor.constraint(equalToConstant: CGFloat(m.jumpBarHeight)),
            bar.topAnchor.constraint(equalTo: nameRow.bottomAnchor), bar.leadingAnchor.constraint(equalTo: leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: trailingAnchor), bar.heightAnchor.constraint(equalToConstant: CGFloat(m.barHeight)),
            rule.topAnchor.constraint(equalTo: bar.bottomAnchor), rule.leadingAnchor.constraint(equalTo: leadingAnchor),
            rule.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: rule.bottomAnchor), scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            excerptsStack.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Rename")
        setAccessibilityIdentifier("rename.mode")
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override var isFlipped: Bool { true }

    public override func draw(_ dirtyRect: NSRect) {
        NSColor.textBackgroundColor.setFill()
        bounds.fill()
    }

    private func toggle(id: String, action: Selector) -> NSButton {
        let b = NSButton(title: "", target: self, action: action)
        b.setButtonType(.pushOnPushOff)
        b.bezelStyle = .recessed
        b.controlSize = .small
        b.setAccessibilityIdentifier(id)
        return b
    }

    /// The toggles' titles and states and the excerpts, for the model now
    /// (`text`: only the name changed, so the lines' text is updated in
    /// place and the name field keeps the keyboard).
    func refresh(text: Bool = false) {
        allToggle.title = mode.allTitle
        allToggle.state = mode.isAllIncluded ? .on : .off
        for (s, b) in scopeToggles {
            b.title = mode.title(s)
            b.state = mode.included.contains(s) ? .on : .off
            b.isEnabled = mode.count(s) > 0
        }
        renameButton.isEnabled = mode.canRename && mode.includedCount > 0
        if text { excerptsStack.updateText(mode) } else { excerptsStack.show(mode, field: nameField) }
    }

    /// The name field's width constraint.
    private(set) var nameWidth: NSLayoutConstraint?

    /// The name's width in the field's font, plus `RenameModeMetrics.nameMargin`.
    func fitNameField() {
        let text = nameField.stringValue.isEmpty ? mode.oldName : nameField.stringValue
        let w = (text as NSString).size(withAttributes: [.font: nameField.font ?? NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)]).width
        nameWidth?.constant = ceil(w) + CGFloat(RenameModeMetrics.nameMargin)
    }

    /// Puts the keyboard in the name, its text selected (§5).
    func focusName() {
        window?.makeFirstResponder(nameField)
        nameField.currentEditor()?.selectAll(nil)
    }

    // MARK: Actions

    @objc func toggleAll() { mode.toggleAll(); refresh() }

    @objc func toggleScope(_ b: NSButton) {
        guard let s = RenameMode.Scope(rawValue: b.tag) else { return }
        mode.toggle(s)
        refresh()
    }

    /// Typing the new name: every excerpt shows it.
    public func controlTextDidChange(_ obj: Notification) {
        mode.newName = nameField.stringValue
        fitNameField()
        refresh(text: true)
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(NSResponder.insertNewline(_:)): rename(); return true
        case #selector(NSResponder.cancelOperation(_:)): cancel(); return true
        default: return false
        }
    }

    public override func cancelOperation(_ sender: Any?) { cancel() }

    /// Sets the new name as typing would (tests).
    public func setName(_ name: String) {
        nameField.stringValue = name
        mode.newName = name
        fitNameField()
        refresh(text: true)
    }

    @objc public func cancel() { onCancel?() }

    @objc public func rename() {
        guard mode.canRename, mode.includedCount > 0 else { return NSSound.beep() }
        onRename?(mode)
    }
}

/// The excerpts: per file a header (glyph, name, count) and its lines, the
/// line number then the text with each occurrence as the new name on a tint.
@MainActor
final class RenameExcerptStack: NSStackView {
    private(set) var lineLabels: [NSTextField] = []
    /// Each file header's checkbox and disclosure triangle (§5).
    private(set) var fileChecks: [String: NSButton] = [:]
    private(set) var fileDisclosures: [String: NSButton] = [:]
    var onToggleFile: ((String) -> Void)?
    var onToggleCollapsed: ((String) -> Void)?
    private var actions: [ClosureTarget] = []
    /// Each plain line's excerpt line (for `updateText`), and the active
    /// line's text after the name field.
    private var lineData: [(line: RenameMode.Excerpt.Line, path: String)] = []
    private(set) var activeAfter: (label: NSTextField, line: RenameMode.Excerpt.Line, path: String)?

    override var isFlipped: Bool { true }

    /// The other occurrences filled blue, the text in the editor's face (§5).
    static func marked(_ text: String, _ marks: [NSRange], _ font: NSFont) -> NSAttributedString {
        let a = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.labelColor])
        for r in marks where NSMaxRange(r) <= a.length {
            a.addAttributes([.backgroundColor: NSColor.controlAccentColor.withAlphaComponent(0.35)], range: r)
        }
        return a
    }

    /// The name changed: every line's text follows, nothing is rebuilt.
    func updateText(_ mode: RenameMode) {
        let mono = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        for (l, d) in zip(lineLabels, lineData) {
            let a = NSMutableAttributedString(string: String(format: "%5d  ", d.line.number), attributes: [.font: mono, .foregroundColor: NSColor.tertiaryLabelColor])
            let p = mode.preview(d.line)
            a.append(Self.marked(p.text, p.marks, mono))
            l.attributedStringValue = a
        }
        if let act = activeAfter, let split = mode.activeSplit(act.line, path: act.path) {
            act.label.attributedStringValue = Self.marked(split.after, split.afterMarks, mono)
        }
    }

    func show(_ mode: RenameMode, field: NSTextField? = nil) {
        let m = RenameModeMetrics.self
        orientation = .vertical
        alignment = .leading
        spacing = 0
        edgeInsets = NSEdgeInsets(top: 10, left: CGFloat(m.sideInset), bottom: 20, right: CGFloat(m.sideInset))
        for v in arrangedSubviews { removeArrangedSubview(v); v.removeFromSuperview() }
        lineLabels = []
        lineData = []
        activeAfter = nil
        fileChecks = [:]
        fileDisclosures = [:]
        actions = []
        let mono = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        for (i, e) in mode.excerpts.enumerated() {
            let header = NSTextField(labelWithString: "")
            let title = NSMutableAttributedString(string: e.name, attributes: [.font: NSFont.boldSystemFont(ofSize: 12), .foregroundColor: NSColor.labelColor])
            title.append(NSAttributedString(string: "  \(e.count)", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
            header.attributedStringValue = title
            header.setAccessibilityIdentifier("rename.file")
            // §5: a disclosure triangle and a checkbox before the file's name.
            let path = e.path
            let fold = ClosureTarget { [weak self] in self?.onToggleCollapsed?(path) }
            let check = ClosureTarget { [weak self] in self?.onToggleFile?(path) }
            actions += [fold, check]
            let disclosure = NSButton(title: "", target: fold, action: #selector(ClosureTarget.fire))
            disclosure.bezelStyle = .disclosure
            disclosure.setButtonType(.pushOnPushOff)
            disclosure.state = mode.collapsedFiles.contains(path) ? .off : .on
            disclosure.setAccessibilityLabel("Show Excerpts")
            let box = NSButton(checkboxWithTitle: "", target: check, action: #selector(ClosureTarget.fire))
            box.state = mode.excludedFiles.contains(path) ? .off : .on
            box.setAccessibilityLabel("Include \(e.name)")
            fileDisclosures[path] = disclosure
            fileChecks[path] = box
            let row = NSStackView(views: [disclosure, box, header])
            row.spacing = 4
            row.heightAnchor.constraint(equalToConstant: CGFloat(m.fileHeaderHeight)).isActive = true
            if i > 0 { setCustomSpacing(CGFloat(m.fileSpacing), after: arrangedSubviews.last!) }
            addArrangedSubview(row)
            let renamesFile = mode.fileRenames.contains { $0.from == e.path }
            if renamesFile {
                let note = NSTextField(labelWithString: "Renames the file to \(mode.newName).\((e.path as NSString).pathExtension)")
                note.font = .systemFont(ofSize: 11)
                note.textColor = .secondaryLabelColor
                addArrangedSubview(note)
            }
            for line in e.lines {
                if let split = mode.activeSplit(line, path: e.path), let field {
                    // §5: the active occurrence is the name field, outlined, in the line.
                    let number = NSTextField(labelWithAttributedString: NSAttributedString(string: String(format: "%5d  ", line.number),
                                                                                           attributes: [.font: mono, .foregroundColor: NSColor.tertiaryLabelColor]))
                    let before = NSTextField(labelWithAttributedString: NSAttributedString(string: split.before, attributes: [.font: mono, .foregroundColor: NSColor.labelColor]))
                    let after = NSTextField(labelWithAttributedString: Self.marked(split.after, split.afterMarks, mono))
                    after.lineBreakMode = .byTruncatingTail
                    activeAfter = (after, line, e.path)
                    field.removeFromSuperview()
                    let row = NSStackView(views: [number, before, field, after])
                    row.spacing = 0
                    row.heightAnchor.constraint(equalToConstant: CGFloat(m.lineHeight)).isActive = true
                    row.setAccessibilityIdentifier("rename.activeLine")
                    addArrangedSubview(row)
                    continue
                }
                let a = NSMutableAttributedString(string: String(format: "%5d  ", line.number), attributes: [.font: mono, .foregroundColor: NSColor.tertiaryLabelColor])
                let p = mode.preview(line)
                a.append(Self.marked(p.text, p.marks, mono))
                let l = NSTextField(labelWithAttributedString: a)
                l.lineBreakMode = .byTruncatingTail
                l.setAccessibilityIdentifier("rename.line")
                l.heightAnchor.constraint(equalToConstant: CGFloat(m.lineHeight)).isActive = true
                addArrangedSubview(l)
                lineLabels.append(l)
                lineData.append((line, e.path))
            }
        }
    }
}
