import Foundation

/// The in-editor find bar both IDEs draw (P-079, `specs/ide/parity-inventory.md`;
/// `specs/ide/source-editor.md` §Find bar): a Find / Replace pop-up, the
/// focused query field (its magnifier menu holds Insert Pattern), the
/// result count ("48 matches"), the Aa (match case) toggle, the match style
/// pop-up ("Contains"), the ‹ › stepper and Done; Replace adds a second
/// row: "With", the replacement, Replace and All. Return steps to the next
/// match; Tab walks the bar's controls in `FindBarControl.tabOrder`.
public enum FindBarMetrics {
    /// The find row's height (points).
    public static let findRowHeight = 32.0
    /// The replace row's height under it.
    public static let replaceRowHeight = 28.0
    /// The bar's height with or without the replace row.
    public static func height(replace: Bool) -> Double { findRowHeight + (replace ? replaceRowHeight : 0) }
    /// The Find / Replace pop-up's width; the "With" label under it takes
    /// the same column so both fields start at one x.
    public static let modeColumnWidth = 88.0
    /// The query and replacement fields' smallest width.
    public static let fieldMinimumWidth = 220.0
    /// Space between the bar's controls.
    public static let spacing = 6.0
    /// The bar's inset at its left and right ends.
    public static let horizontalInset = 8.0

    // MARK: Motion (reference: the inventory row's frame timings)

    /// The slides are the shared catalogue's (`MotionCatalog+Editor.swift`).
    public static let slideIn = Motion.findBarSlideIn
    public static let replaceRowSlide = Motion.findBarReplaceRowSlide
    public static let slideOut = Motion.findBarSlideOut

    /// The curve for a change of the bar's height from `from` to `to`.
    public static func curve(from: Double, to: Double) -> Motion.Curve {
        if to <= 0 { return slideOut }
        if from <= 0 { return slideIn }
        return replaceRowSlide
    }
}

/// The bar's first pop-up.
public enum FindBarMode: Int, CaseIterable, Sendable {
    case find, replace

    public var title: String { self == .find ? "Find" : "Replace" }
}

/// The match style pop-up ("Contains"; the Find navigator's four styles).
public enum FindBarMatchStyle: Int, CaseIterable, Sendable {
    case contains, matchingWord, startingWith, endingWith

    public var title: String {
        switch self {
        case .contains: "Contains"
        case .matchingWord: "Matches Word"
        case .startingWith: "Starts With"
        case .endingWith: "Ends With"
        }
    }

    public init(_ options: WorkspaceSearch.Options) {
        if options.wholeWord {
            self = .matchingWord
        } else {
            switch options.anchor {
            case .start: self = .startingWith
            case .end: self = .endingWith
            case .none: self = .contains
            }
        }
    }

    /// `options` with this style.
    public func applied(to options: WorkspaceSearch.Options) -> WorkspaceSearch.Options {
        var o = options
        o.wholeWord = self == .matchingWord
        o.anchor = switch self {
        case .startingWith: .start
        case .endingWith: .end
        default: .none
        }
        return o
    }
}

/// The query field's magnifier menu: Insert Pattern ▸ (these), then
/// Regular Expression. Inserting a pattern turns Regular Expression on,
/// since the inserted text is a pattern.
public enum FindBarPattern: CaseIterable, Sendable {
    case anyCharacters, wordCharacter, digit, whitespace, startOfLine, endOfLine, tab, lineBreak

    public var title: String {
        switch self {
        case .anyCharacters: "Any Characters"
        case .wordCharacter: "Word Character"
        case .digit: "Digit"
        case .whitespace: "Whitespace"
        case .startOfLine: "Start of Line"
        case .endOfLine: "End of Line"
        case .tab: "Tab"
        case .lineBreak: "Line Break"
        }
    }

    /// The regular-expression text inserted.
    public var pattern: String {
        switch self {
        case .anyCharacters: ".*"
        case .wordCharacter: "\\w"
        case .digit: "\\d"
        case .whitespace: "\\s"
        case .startOfLine: "^"
        case .endOfLine: "$"
        case .tab: "\\t"
        case .lineBreak: "\\n"
        }
    }

    public static let menuTitle = "Insert Pattern"
    /// The bar's button that shows the patterns (§9: "+").
    public static let buttonTitle = "+"
    /// The replacement field's placeholder (§9).
    public static let replacementPlaceholder = "Text"
    public static let regularExpressionTitle = "Regular Expression"

    /// The query after inserting `pattern` at `offset` (UTF-16), and the
    /// caret after it; a text-mode query is escaped first so that it keeps
    /// matching what it matched.
    public static func insert(_ p: FindBarPattern, into query: String, at offset: Int, wasRegularExpression: Bool) -> (query: String, caret: Int) {
        let ns = query as NSString
        let at = max(0, min(offset, ns.length))
        if wasRegularExpression {
            let q = ns.replacingCharacters(in: NSRange(location: at, length: 0), with: p.pattern)
            return (q, at + (p.pattern as NSString).length)
        }
        let before = NSRegularExpression.escapedPattern(for: ns.substring(to: at))
        let after = NSRegularExpression.escapedPattern(for: ns.substring(from: at))
        return (before + p.pattern + after, (before as NSString).length + (p.pattern as NSString).length)
    }
}

/// The result count beside the query field.
public enum FindBarCount {
    /// "36 matches", "1 match", "0 matches" (§9); nothing without a query.
    public static func text(query: String, matches: Int) -> String {
        guard !query.isEmpty else { return "" }
        switch matches {
        case 1: return "1 match"
        default: return "\(matches) matches"
        }
    }

    /// After Replace All: "Replaced 3".
    public static func replaced(_ count: Int) -> String { "Replaced \(count)" }
}

/// The bar's controls, for Tab and the accessibility tree.
public enum FindBarControl: String, CaseIterable, Sendable {
    case mode, query, matchCase, matchStyle, stepper, done, replacement, replaceOne, replaceAll

    /// Tab's order from the query field: across the find row, then the
    /// replace row when shown, then the mode pop-up, and around again.
    /// Shift-Tab walks it backwards.
    public static func tabOrder(replace: Bool) -> [FindBarControl] {
        [.query, .matchCase, .matchStyle, .stepper, .done] + (replace ? [.replacement, .replaceOne, .replaceAll] : []) + [.mode]
    }

    /// The control after (or before) `self` in Tab's order.
    public func next(replace: Bool, backward: Bool = false) -> FindBarControl {
        let order = Self.tabOrder(replace: replace)
        guard let i = order.firstIndex(of: self) else { return .query }
        return order[(i + (backward ? order.count - 1 : 1)) % order.count]
    }

    /// The accessibility label.
    public var label: String {
        switch self {
        case .mode: "Find Mode"
        case .query: "Find"
        case .matchCase: "Match Case"
        case .matchStyle: "Match Style"
        case .stepper: "Previous and Next Match"
        case .done: "Done"
        case .replacement: "With"
        case .replaceOne: "Replace"
        case .replaceAll: "Replace All"
        }
    }
}
