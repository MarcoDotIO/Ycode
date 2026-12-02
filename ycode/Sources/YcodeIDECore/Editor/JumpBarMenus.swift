import Foundation

/// One row of a jump-bar menu, in a form both IDEs draw: AppKit's `NSMenu`
/// and OpenViews' `Menu`.
public struct JumpBarMenuItem: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// A row that does something when chosen.
        case item
        /// A row whose sub-menu holds `children`.
        case submenu
        /// A grey section heading (a `// MARK:` section, "Counterparts").
        case heading
        case separator
    }

    /// What choosing the row does.
    public enum Action: Equatable, Sendable {
        case none
        /// Opens the file (at a line).
        case open(path: String, line: Int?)
        /// Goes to a line of the open file (a symbol).
        case line(Int)
        /// Related Items ▸ Recent Files ▸ Clear Menu.
        case clearRecentFiles
        /// Related Items ▸ Recent Files ▸ Number of Recent Files ▸ n.
        case setRecentFilesLimit(Int)
    }

    public var kind: Kind
    public var title: String
    public var action: Action
    public var isEnabled: Bool
    /// A check mark (the current file or group, the chosen limit).
    public var isChecked: Bool
    /// A MARK section's title: bold, after the red flag glyph (§7).
    public var isBold = false
    /// The navigator glyph's file name (files) or "folder" (groups).
    public var glyphName: String?
    /// A symbol's kind tile (P-075) and its nesting depth.
    public var tile: SymbolTile?
    public var indent: Int
    /// A declaration's enclosing declarations, outermost first (the
    /// filtered list's title prefix).
    public var parents: [String] = []
    public var children: [JumpBarMenuItem]

    public init(kind: Kind = .item, title: String, action: Action = .none, isEnabled: Bool = true, isChecked: Bool = false,
                glyphName: String? = nil, tile: SymbolTile? = nil, indent: Int = 0, children: [JumpBarMenuItem] = []) {
        self.kind = kind
        self.title = title
        self.action = action
        self.isEnabled = isEnabled
        self.isChecked = isChecked
        self.glyphName = glyphName
        self.tile = tile
        self.indent = indent
        self.children = children
    }

    public static let separator = JumpBarMenuItem(kind: .separator, title: "")
    public static func heading(_ t: String) -> JumpBarMenuItem { JumpBarMenuItem(kind: .heading, title: t, isEnabled: false) }
    /// The row an empty menu shows.
    public static let noItems = JumpBarMenuItem(title: "No Items", isEnabled: false)
}

/// The jump bar's segments as menus (P-074; `parity-inventory.md`, rows 143
/// and 144): every segment is a pop-up that opens on mouse-down in one frame.
/// The project segment lists the project's contents (groups, the targets'
/// groups and Products as sub-menus); a group or file segment lists its
/// siblings with the current one checked (groups as sub-menus); the symbol
/// segment lists the document outline with its `// MARK:` sections and the
/// kinds' tiles. Typing while a menu is open filters it: still to observe,
/// so `typeToFilter` names Ycode's choice (the menus' own type-select).
public enum JumpBarSegmentMenus {
    /// Whether typing in an open segment menu selects the first match
    /// (AppKit's and OpenViews' type-select). OPEN: the reference's filter
    /// is still to observe (`b6-common.md` §3).
    public static let typeToFilter = true
    /// The pressed segment's tint before its menu opens (P-074: a pressed
    /// tint, the menu in one frame +123…+210 ms). OPEN: the tint's colour
    /// was not measured; Ycode darkens the segment's ink by this fraction.
    public static let pressedInkDarkening = 0.25

    /// The nodes of the project tree down to the file at `path` (the trail
    /// `WorkspaceChrome.jumpPath` titles), root first; empty when the file
    /// is not in the tree.
    public static func trail(to path: String, in root: NavigatorNode) -> [NavigatorNode] {
        var found: [NavigatorNode] = []
        func search(_ n: NavigatorNode, _ trail: [NavigatorNode]) -> Bool {
            if n.path == path && n.kind == .file { found = trail + [n]; return true }
            return n.children.contains { search($0, trail + [n]) }
        }
        _ = search(root, [])
        return found
    }

    /// The menu of path segment `index` for the file at `path`.
    public static func menu(segment index: Int, path: String, root: NavigatorNode) -> [JumpBarMenuItem] {
        let t = trail(to: path, in: root)
        guard t.indices.contains(index) else { return [JumpBarMenuItem(title: (path as NSString).lastPathComponent, action: .open(path: path, line: nil), isChecked: true, glyphName: (path as NSString).lastPathComponent)] }
        let items: [JumpBarMenuItem]
        if index == 0 {
            items = entries(t[0].children, current: index + 1 < t.count ? t[index + 1] : nil)
        } else {
            items = entries(t[index - 1].children, current: t[index])
        }
        return items.isEmpty ? [.noItems] : items
    }

    /// Navigator rows as menu rows: files open, groups and folders hold
    /// their contents; `current` is checked.
    public static func entries(_ nodes: [NavigatorNode], current: NavigatorNode? = nil) -> [JumpBarMenuItem] {
        nodes.map { n in
            if n.kind == .file {
                return JumpBarMenuItem(title: n.name, action: n.path.map { .open(path: $0, line: nil) } ?? .none,
                                       isChecked: n === current, glyphName: n.name)
            }
            let kids = entries(n.children)
            return JumpBarMenuItem(kind: .submenu, title: n.name, isChecked: n === current, glyphName: "folder",
                                   children: kids.isEmpty ? [.noItems] : kids)
        }
    }

    /// The symbol segment's menu (P-074, P-075): the document's
    /// declarations depth first, indented, each with its kind tile and its
    /// name with argument labels; `// MARK:` comments head their sections
    /// (`// MARK: -` adds a separator before the heading).
    /// The document-items menu narrowed by its filter field (§7: typing in
    /// ⌃6 shows a field at the menu's top and narrows the list): the
    /// declarations and to-do rows whose names hold `query` (any case);
    /// section titles and separators go while a query is typed.
    /// A narrowed row keeps its place: a member's title is prefixed with
    /// its enclosing declarations' names (`Ledger › lookup(_:)`), since
    /// the section titles and the parents' own rows are gone (fix round 3:
    /// eight bare `lookup(_:)` rows could not be told apart).
    public static func filtered(_ items: [JumpBarMenuItem], query: String) -> [JumpBarMenuItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return items }
        let kept = items.filter { $0.kind == .item && !$0.isBold && $0.action != .none && $0.title.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .map { item -> JumpBarMenuItem in
                var r = item
                r.indent = 0
                if !item.parents.isEmpty { r.title = (item.parents + [item.title]).joined(separator: parentSeparator) }
                return r
            }
        return kept.isEmpty ? [.noItems] : kept
    }

    /// Between a narrowed row's parents and its name.
    public static let parentSeparator = " \u{203A} "

    /// The filter field's placeholder (OPEN: not observed).
    public static let filterPlaceholder = "Filter"

    public static func symbolMenu(_ symbols: [SymbolScanner.Symbol], marks: [SourceMark], current: SymbolScanner.Symbol?) -> [JumpBarMenuItem] {
        // `editor-depth-observed.md` §7: MARK sections are bold titles with a
        // red flag glyph, separated from each other; their items indented
        // under them with their kind tiles; to-do comments are rows too.
        let flat = DocumentSymbols.flattened(symbols)
        var out: [JumpBarMenuItem] = []
        var pending = marks.sorted { $0.line < $1.line }[...]
        var inSection = false
        func emit(_ m: SourceMark) {
            if m.isTodo {
                // A to-do row, after its glyph (`TodoGlyph`).
                out.append(JumpBarMenuItem(title: m.title, action: .line(m.line), glyphName: SourceMark.todoGlyph, indent: inSection ? 1 : 0))
                return
            }
            if !out.isEmpty { out.append(.separator) }
            if !m.title.isEmpty {
                var h = JumpBarMenuItem(title: m.title, action: .line(m.line), glyphName: SourceMark.flagGlyph)
                h.isBold = true
                out.append(h)
            }
            inSection = !m.title.isEmpty
        }
        var names: [String] = []
        for (depth, s) in flat {
            while let m = pending.first, m.line <= s.line {
                pending = pending.dropFirst()
                emit(m)
            }
            names = Array(names.prefix(depth))
            var row = JumpBarMenuItem(title: s.displayName, action: .line(s.line), isChecked: s == current,
                                      tile: SymbolTile(kind: s.kind, isMember: depth > 0), indent: depth + (inSection ? 1 : 0))
            row.parents = names
            out.append(row)
            names.append(s.name)
        }
        for m in pending { emit(m) }
        return out.isEmpty ? [.noItems] : out
    }
}

/// A `// MARK:` comment: its line, its title and whether it asks for a
/// separator (`// MARK: - Title`).
public struct SourceMark: Equatable, Sendable {
    public var line: Int
    public var title: String
    public var separator: Bool
    /// A to-do or fix-me comment: listed as a row, not a section.
    public var isTodo: Bool

    public init(line: Int, title: String, separator: Bool, isTodo: Bool = false) {
        self.line = line
        self.title = title
        self.separator = separator
        self.isTodo = isTodo
    }

    /// The red flag glyph of a MARK section's bold title (§7).
    public static let flagGlyph = "flag.fill"
    public static let flagColor: UInt32 = 0xFF453A
    /// The glyph of a to-do row (`TodoGlyph`).
    public static let todoGlyph = "todo"

    /// The marks of a file: `// MARK:` lines in
    /// Swift and the C family, `#pragma mark` in the C family (1-based lines).
    public static func marks(in text: String) -> [SourceMark] {
        var out: [SourceMark] = []
        var line = 0
        text.enumerateLines { raw, _ in
            line += 1
            let s = raw.trimmingCharacters(in: .whitespaces)
            var rest: Substring
            if s.hasPrefix("//") {
                rest = s.dropFirst(2).drop { $0 == " " || $0 == "\t" }
                for todo in ["TODO:", "FIXME:"] where rest.hasPrefix(todo) {
                    out.append(SourceMark(line: line, title: String(rest).trimmingCharacters(in: .whitespaces), separator: false, isTodo: true))
                    return
                }
                guard rest.hasPrefix("MARK:") else { return }
                rest = rest.dropFirst(5)
            } else if s.hasPrefix("#pragma mark") {
                rest = s.dropFirst("#pragma mark".count)
            } else {
                return
            }
            var t = rest.trimmingCharacters(in: .whitespaces)
            var sep = false
            if t.hasPrefix("-") {
                sep = true
                t = String(t.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            out.append(SourceMark(line: line, title: t, separator: sep))
        }
        return out
    }
}

/// A declaration's kind tile in the jump bar and its menu (P-075): a
/// letter in a small rounded square, tinted by kind. The reference's "M"
/// (method), "P" (property) and "F" (function) are observed; the other
/// letters and every tint are Ycode's own (OPEN), one table for both IDEs.
public struct SymbolTile: Equatable, Sendable {
    public var letter: String
    /// The tint, sRGB.
    public var color: UInt32

    public init(letter: String, color: UInt32) {
        self.letter = letter
        self.color = color
    }

    /// The tile of `kind`; `isMember`: declared inside a type (a function
    /// there is a method).
    public init(kind: SymbolScanner.Symbol.Kind, isMember: Bool) {
        // `editor-depth-observed.md` §6 (the completion list's tiles, which
        // the jump bar's menu shows too): E enum, I initializer, V variable,
        // K enum case, M method, T type alias, f function, S struct, P
        // property. C, Pr, Ex, A and # are Ycode's (OPEN).
        switch kind {
        case .function: self.init(letter: isMember ? "M" : "f", color: isMember ? Self.blue : Self.function)
        case .initializer: self.init(letter: "I", color: Self.blue)
        case .macro: self.init(letter: "#", color: Self.blue)
        case .property: self.init(letter: isMember ? "P" : "V", color: isMember ? Self.teal : Self.variable)
        case .enumCase: self.init(letter: "K", color: Self.enumCase)
        case .class, .interface, .implementation: self.init(letter: "C", color: Self.purple)
        case .struct: self.init(letter: "S", color: Self.purple)
        case .enum: self.init(letter: "E", color: Self.orange)
        case .protocol: self.init(letter: "Pr", color: Self.purple)
        case .actor: self.init(letter: "A", color: Self.purple)
        case .typealias: self.init(letter: "T", color: Self.typealiasOrange)
        case .extension: self.init(letter: "Ex", color: Self.orange)
        }
    }

    /// The tile's side and corner radius, and the letter's size. OPEN.
    public static let side = 12.0
    public static let cornerRadius = 3.0
    public static let letterSize = 8.5
    /// From the tile to the name. OPEN.
    public static let gap = 4.0

    // Tints: measured (§6) where given in hex; "blue", "purple" and "teal"
    // were named only (OPEN: Ycode's).
    static let orange: UInt32 = 0xFFA914
    static let blue: UInt32 = 0x3B92D4
    static let variable: UInt32 = 0x39C54E
    static let enumCase: UInt32 = 0x3BE155
    static let typealiasOrange: UInt32 = 0xDF9617
    static let function: UInt32 = 0x3CE155
    static let purple: UInt32 = 0x9E5CD9
    static let teal: UInt32 = 0x3AAFB9
}

/// The Related Items menu (P-076; the jump bar's grid button and View ▸
/// Editor ▸ Show Related Items ⌃1): it opens at the jump bar's left end in
/// one frame, with Recent Files › (the files, then Clear Menu and Number of
/// Recent Files ›), Locally Modified Files ›, Counterparts, Preprocess,
/// Assembly, Generated Interface ›, Documentation Preview and Disassembly.
/// Ycode has no preprocessor, assembly, generated-interface, documentation
/// preview or disassembly views of a source file yet: those rows are listed
/// disabled. The Counterparts mode menu is still to observe (`b6-common.md`
/// §3): Counterparts is a sub-menu of the file's counterparts when it has
/// some, else a disabled row.
public enum RelatedItemsMenu {
    public static let title = "Related Items"
    /// The rows' titles, in order.
    public static let recentFiles = "Recent Files"
    public static let clearMenu = "Clear Menu"
    public static let numberOfRecentFiles = "Number of Recent Files"
    public static let locallyModifiedFiles = "Locally Modified Files"
    public static let counterparts = "Counterparts"
    public static let unavailableRows = ["Preprocess", "Assembly"]
    public static let generatedInterface = "Generated Interface"
    public static let documentationPreview = "Documentation Preview"
    public static let disassembly = "Disassembly"
    /// The choices of Number of Recent Files. OPEN: the reference's list was
    /// not opened; Ycode's own steps.
    public static let recentLimits = [5, 10, 15, 20, 30, 40, 50]
    public static let defaultRecentLimit = 10
    static let limitKey = "RelatedItemsRecentFilesLimit"

    /// How many recent files the menu lists (Number of Recent Files).
    public static var recentLimit: Int {
        get {
            let v = UserDefaults.standard.integer(forKey: limitKey)
            return recentLimits.contains(v) ? v : defaultRecentLimit
        }
        set { UserDefaults.standard.set(newValue, forKey: limitKey) }
    }

    /// The menu's rows. `recent`: the workspace's recent files, newest
    /// first; `modified`: files with local changes (source control status
    /// M, A, …); `counterparts`: the focused file's.
    public static func items(recent: [String], modified: [String], counterparts: [String], current: String?,
                             limit: Int = recentLimit) -> [JumpBarMenuItem] {
        func file(_ p: String) -> JumpBarMenuItem {
            let name = (p as NSString).lastPathComponent
            return JumpBarMenuItem(title: name, action: .open(path: p, line: nil), isChecked: p == current, glyphName: name)
        }
        var seen = Set<String>()
        let shownRecent = recent.filter { seen.insert($0).inserted }.prefix(limit).map(file)
        var recentRows = shownRecent.isEmpty ? [JumpBarMenuItem.noItems] : Array(shownRecent)
        recentRows.append(.separator)
        recentRows.append(JumpBarMenuItem(title: clearMenu, action: .clearRecentFiles, isEnabled: !recent.isEmpty))
        recentRows.append(JumpBarMenuItem(kind: .submenu, title: numberOfRecentFiles, children: recentLimits.map {
            JumpBarMenuItem(title: "\($0)", action: .setRecentFilesLimit($0), isChecked: $0 == limit)
        }))
        let modifiedRows = modified.isEmpty ? [JumpBarMenuItem.noItems] : modified.map(file)
        // `editor-depth-observed.md` §1: groups, separated.
        var out: [JumpBarMenuItem] = [
            JumpBarMenuItem(kind: .submenu, title: recentFiles, children: recentRows),
            JumpBarMenuItem(kind: .submenu, title: locallyModifiedFiles, children: modifiedRows),
            .separator,
        ]
        if counterparts.isEmpty {
            // A Swift file with no counterpart: one disabled row, no count.
            out.append(JumpBarMenuItem(title: Self.counterparts, isEnabled: false))
        } else {
            out.append(JumpBarMenuItem(kind: .submenu, title: "\(Self.counterparts) (\(counterparts.count))", children: counterparts.map(file)))
        }
        out.append(.separator)
        out += unavailableRows.map { JumpBarMenuItem(title: $0, isEnabled: false) }
        out.append(.separator)
        if counterparts.isEmpty { out.append(JumpBarMenuItem(title: documentationPreview, isEnabled: false)) }
        out.append(JumpBarMenuItem(title: disassembly, isEnabled: false))
        out.append(.separator)
        out.append(JumpBarMenuItem(kind: .submenu, title: generatedInterface, isEnabled: false, children: [.noItems]))
        return out
    }
}

/// The glyph before a to-do or fix-me row in the document items (§7 lists
/// those comments as rows; their glyph was not described, so this one is
/// Ycode's own, OPEN): three bullets with lines, grey, drawn the same way
/// by both IDEs from these rectangles in a `side`-point box (origin top
/// left).
public enum TodoGlyph {
    public static let side = 12.0
    public static let color: UInt32 = 0x8E8E93
    /// (x, y, width, height), y down.
    public static let rects: [(Double, Double, Double, Double)] = [0.5, 5, 9.5].flatMap { y in
        [(0.5, y, 2.0, 2.0), (4.0, y + 0.25, 7.5, 1.5)]
    }
}
