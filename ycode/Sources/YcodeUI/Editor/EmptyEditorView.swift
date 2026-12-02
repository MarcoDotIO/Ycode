import AppKit
import YcodeIDECore

/// The editor with no document (`specs/ide/reference-ui-4.md` §9): an Open
/// Quickly field, a "Recent Files" heading and the recent files (icon, name
/// without extension, folder breadcrumb). Clicking a row opens it; typing
/// in the field searches like Open Quickly.
@MainActor
public final class EmptyEditorView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    public struct Row: Equatable {
        public var path: String
        public var name: String
        public var breadcrumb: String
        public var line: Int?
    }

    public let field = NSSearchField()
    public let heading = NSTextField(labelWithString: "Recent Files")
    let table = NSTableView()
    public private(set) var rows: [Row] = []
    var recent: [String] = []
    var candidates: [FuzzyMatch.Candidate] = []
    var root: String = ""
    var onOpen: ((String, Int?) -> Void)?

    /// A row for a path: the name without extension and the folder path
    /// relative to `root`, joined with " › ".
    public static func row(path: String, root: String, line: Int? = nil) -> Row {
        let url = URL(fileURLWithPath: path)
        var folder = url.deletingLastPathComponent().path
        if !root.isEmpty, folder.hasPrefix(root) {
            folder = String(folder.dropFirst(root.count))
        }
        let crumbs = folder.split(separator: "/").map(String.init)
        return Row(path: path, name: url.deletingPathExtension().lastPathComponent, breadcrumb: crumbs.joined(separator: " › "), line: line)
    }

    /// The editor's background in the window's appearance (a colour
    /// resolved once at creation stayed dark in a light window, against the
    /// pure white of `editor-area.md` E.5).
    public override var wantsUpdateLayer: Bool { true }
    public override func updateLayer() {
        layer?.backgroundColor = Theme.backgroundColor.cgColor
    }

    /// The field's rounded box and magnifier (P-032, `StartPageMetrics`).
    let fieldBox = StartPageFieldBox()
    private var fieldWidth: NSLayoutConstraint!

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        field.placeholderString = "Open Quickly"
        field.font = .systemFont(ofSize: CGFloat(StartPageMetrics.fieldTextSize))
        field.delegate = self
        StartPageFieldBox.strip(field)
        heading.font = .boldSystemFont(ofSize: 13)
        heading.textColor = .secondaryLabelColor
        table.addTableColumn(NSTableColumn(identifier: .init("r")))
        table.headerView = nil
        table.rowHeight = 36
        table.backgroundColor = .clear
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        for v in [fieldBox, heading, scroll] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        field.translatesAutoresizingMaskIntoConstraints = false
        fieldBox.addSubview(field)
        typealias M = StartPageMetrics
        fieldWidth = fieldBox.widthAnchor.constraint(equalToConstant: CGFloat(M.fieldWidth))
        NSLayoutConstraint.activate([
            // One Open Quickly field, 702 × 40 (§4), narrower in a narrow editor.
            fieldBox.topAnchor.constraint(equalTo: topAnchor, constant: CGFloat(M.fieldTop)),
            fieldBox.centerXAnchor.constraint(equalTo: centerXAnchor),
            fieldWidth, fieldBox.heightAnchor.constraint(equalToConstant: CGFloat(M.fieldHeight)),
            field.leadingAnchor.constraint(equalTo: fieldBox.leadingAnchor, constant: CGFloat(M.textInset)),
            field.trailingAnchor.constraint(equalTo: fieldBox.trailingAnchor, constant: -CGFloat(M.trailingInset)),
            field.centerYAnchor.constraint(equalTo: fieldBox.centerYAnchor),
            heading.topAnchor.constraint(equalTo: fieldBox.bottomAnchor, constant: 22),
            heading.leadingAnchor.constraint(equalTo: fieldBox.leadingAnchor),
            scroll.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 6),
            scroll.leadingAnchor.constraint(equalTo: fieldBox.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: fieldBox.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -20),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Recent files, most recent first.
    func configure(recent: [String], candidates: [FuzzyMatch.Candidate], root: String) {
        self.recent = recent
        self.candidates = candidates
        self.root = root
        search(field.stringValue)
    }

    /// Typing: an empty query lists Recent Files; otherwise Open Quickly
    /// matches (the heading reads as the results).
    public func search(_ q: String) {
        field.stringValue = q
        if q.isEmpty {
            heading.stringValue = "Recent Files"
            rows = recent.map { Self.row(path: $0, root: root) }
        } else {
            heading.stringValue = "Open Quickly"
            rows = FuzzyMatch.search(q, in: candidates).map { c in
                var r = Self.row(path: c.path, root: root, line: c.line)
                if c.kind == .symbol { r.name = c.title; r.breadcrumb += " › " + c.detail }
                return r
            }
        }
        table.reloadData()
        // The heading and the rows always show under the field (§4).
        heading.isHidden = false
        table.enclosingScrollView?.isHidden = false
        fieldBox.needsDisplay = true
    }

    public override func layout() {
        fieldWidth.constant = CGFloat(StartPageMetrics.fieldWidth(forEditorWidth: Double(bounds.width)))
        super.layout()
    }

    public func controlTextDidChange(_ obj: Notification) { search(field.stringValue) }
    public func controlTextDidBeginEditing(_ obj: Notification) { fieldBox.needsDisplay = true }
    public func controlTextDidEndEditing(_ obj: Notification) { fieldBox.needsDisplay = true }

    /// The ring follows the keyboard focus (it is drawn by the box).
    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        fieldBox.needsDisplay = true
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) { open(row: max(0, table.selectedRow)); return true }
        return false
    }

    @objc func clicked() { if table.clickedRow >= 0 { open(row: table.clickedRow) } }

    /// Opens a row (a click).
    public func open(row: Int) {
        guard rows.indices.contains(row) else { return }
        onOpen?(rows[row].path, rows[row].line)
    }

    public func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    public func tableView(_ tableView: NSTableView, viewFor c: NSTableColumn?, row: Int) -> NSView? {
        let r = rows[row]
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: r.path))
        icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 20).isActive = true
        let name = NSTextField(labelWithString: r.name)
        name.font = .systemFont(ofSize: 12, weight: .medium)
        let crumb = NSTextField(labelWithString: r.breadcrumb)
        crumb.font = .systemFont(ofSize: 10)
        crumb.textColor = .secondaryLabelColor
        crumb.lineBreakMode = .byTruncatingHead
        let text = NSStackView(views: [name, crumb])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 0
        let s = NSStackView(views: [icon, text])
        s.spacing = 8
        return s
    }
}

extension SourceEditorController {
    /// Shows the empty-editor view over the text (no document open),
    /// below the jump bar, which reads "No Selection" (`reference-ui-5.md`
    /// §3.5, L8).
    public func showEmptyState(recent: [String], candidates: [FuzzyMatch.Candidate], root: String, onOpen: @escaping (String, Int?) -> Void) {
        _ = view
        let v = emptyView ?? EmptyEditorView()
        v.onOpen = onOpen
        v.configure(recent: recent, candidates: candidates, root: root)
        if v.superview == nil {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v, positioned: .above, relativeTo: nil)
            NSLayoutConstraint.activate([
                v.topAnchor.constraint(equalTo: jumpBar.bottomAnchor), v.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                v.leadingAnchor.constraint(equalTo: view.leadingAnchor), v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            ])
        }
        emptyHolder.view = v
    }

    public func hideEmptyState() {
        emptyHolder.view?.removeFromSuperview()
        emptyHolder.view = nil
        emptyHolder.placeholder?.removeFromSuperview()
        emptyHolder.placeholder = nil
    }

    public var emptyView: EmptyEditorView? { emptyHolder.view }

    /// A pane with nothing to show beside another pane (the assistant with
    /// no counterpart, a split's pane whose file was closed): "No Editor"
    /// centred on the editor's background under its jump bar; no text,
    /// gutter or scroll bar (P-066, `EditorPanePlaceholder`).
    public func showNoEditor() {
        _ = view
        showText("", title: "")
        pathComponents = []
        jumpBar.symbolTitle = nil
        textView.caretLine = nil
        gutter.caretLine = nil
        showsNoDocument = true
        emptyHolder.view?.removeFromSuperview()   // not the start page as well
        emptyHolder.view = nil
        emptyHolder.placeholder?.removeFromSuperview()
        let v = NoEditorPlaceholderView()
        v.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(v, positioned: .above, relativeTo: nil)
        NSLayoutConstraint.activate([
            v.topAnchor.constraint(equalTo: jumpBar.bottomAnchor), v.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            v.leadingAnchor.constraint(equalTo: view.leadingAnchor), v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        emptyHolder.placeholder = v
    }

    /// The "No Editor" placeholder, while shown.
    public var noEditorPlaceholder: NoEditorPlaceholderView? { emptyHolder.placeholder }
}

/// "No Editor" centred in an empty pane, in the secondary label colour at
/// the size of the editor's other empty-state titles.
@MainActor
public final class NoEditorPlaceholderView: NSView {
    public let label = NSTextField(labelWithString: EditorPanePlaceholder.title)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        label.font = .systemFont(ofSize: CGFloat(EditorPanePlaceholder.fontSize), weight: .regular)
        label.textColor = .tertiaryLabelColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo: centerXAnchor), label.centerYAnchor.constraint(equalTo: centerYAnchor)])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public override var wantsUpdateLayer: Bool { true }
    public override func updateLayer() { layer?.backgroundColor = Theme.backgroundColor.cgColor }
}

/// Holds the empty view (an extension cannot add stored properties).
@MainActor final class EmptyStateHolder {
    var view: EmptyEditorView?
    var placeholder: NoEditorPlaceholderView?
}
