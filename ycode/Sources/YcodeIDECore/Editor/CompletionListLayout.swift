import Foundation
import YcodeLanguage

/// The completion list both IDEs draw (P-081, `specs/ide/parity-inventory.md`):
/// 247 points wide on the glass fill (#313030 in dark), 22-point rows, a
/// filled kind tile before each name (P cyan, M blue, a grey ● for `self`
/// and other keywords), the selected row a subtle grey (#373636), the
/// argument labels after the base name dimmed and no type column; under the
/// list a detail pane with the selected item's coloured declaration and its
/// summary. A list asked for with nothing typed (after a ".", or ⌃Space
/// between words) is in name order ("area, radius, scaled(by:), self"); a
/// list for a typed prefix keeps the server's relevance order. The list is
/// an accessibility dialog with one button per item (P-206).
public enum CompletionListLayout {
    /// The list's width.
    public static let width = 247.0
    /// One row.
    public static let rowHeight = 22.0
    /// Rows shown before the list scrolls (§6: about 9–10).
    public static let maxRows = 9
    /// The list's inner padding above the first and below the last row.
    public static let padding = 4.0
    /// The panel's corners.
    public static let cornerRadius = 8.0
    /// The selection's inset from the list's sides and its corners.
    public static let selectionInset = 4.0
    public static let selectionRadius = 5.0
    /// The kind tile: its side, corners, and its left edge from the list's.
    public static let tileSize = 16.0
    public static let tileRadius = 4.0
    public static let tileInset = 8.0
    /// The name's left edge from the list's (after the tile and 6 points).
    public static var labelInset: Double { tileInset + tileSize + 6 }
    /// The row's text size.
    public static let labelFontSize = 12.0
    /// The tile's letter size.
    public static let tileFontSize = 10.0

    // MARK: Colours (sRGB hex)

    /// The list's fill: dark #262626 (`editor-depth-observed.md` §6); light
    /// not recorded, the near-white of Ycode's other panels (best evidence).
    public static func fill(dark: Bool) -> UInt32 { dark ? 0x262626 : 0xF6F6F6 }
    /// The detail pane's fill: dark #2C2C2C (§6); light best evidence.
    public static func detailFill(dark: Bool) -> UInt32 { dark ? 0x2C2C2C : 0xEFEFEF }
    /// The selected row: dark #373636 (measured, subtle); light not
    /// recorded (best evidence).
    public static func selection(dark: Bool) -> UInt32 { dark ? 0x373636 : 0xE2E2E2 }
    /// The hairline between the list and the detail pane.
    public static func divider(dark: Bool) -> UInt32 { dark ? 0x4A4949 : 0xD8D8D8 }

    // MARK: Detail pane (type sizes still to observe: one constant each)

    /// The declaration's size in the detail pane (not yet measured).
    public static let detailDeclarationFontSize = 11.0
    /// The summary's size (not yet measured).
    public static let detailSummaryFontSize = 11.0
    /// Inner padding of the detail pane.
    public static let detailPadding = 8.0
    /// Space between the declaration and the summary.
    public static let detailSpacing = 4.0
    /// The summary's line pitch and most lines.
    public static let detailLineHeight = 14.0
    public static let detailSummaryMaxLines = 3
    /// The declaration's line height.
    public static let detailDeclarationLineHeight = 15.0

    /// The list's height for `rows` items (without the detail pane).
    public static func listHeight(rows: Int) -> Double { Double(min(rows, maxRows)) * rowHeight + 2 * padding }

    /// The detail pane's height for an item, given the summary's wrapped line count.
    public static func detailHeight(summaryLines: Int) -> Double {
        let lines = min(summaryLines, detailSummaryMaxLines)
        return 2 * detailPadding + detailDeclarationLineHeight + (lines > 0 ? detailSpacing + Double(lines) * detailLineHeight : 0)
    }

    // MARK: Kind tiles

    /// A row's kind tile: a letter on a filled rounded square, or a dot.
    public struct Tile: Equatable, Sendable {
        /// The letter; nil draws a dot (keywords such as `self`).
        public var letter: String?
        /// The tile's fill.
        public var fill: UInt32
    }

    /// The tiles' colours (§6): orange enum and type alias, blue
    /// initializer and method, green variable, constant, enum case, function
    /// and local, purple struct (and other types), teal property, a grey dot
    /// for keywords.
    public static let orange: UInt32 = 0xFFA914
    public static let aliasOrange: UInt32 = 0xDF9617
    public static let blue: UInt32 = 0x3B92D4
    public static let green: UInt32 = 0x39C54E
    public static let caseGreen: UInt32 = 0x3BE155
    public static let functionGreen: UInt32 = 0x3CE155
    public static let purple: UInt32 = 0x8E59C9
    public static let cyan: UInt32 = 0x2AA7C9
    public static let grey: UInt32 = 0x6E6E73

    /// The tile for an LSP `CompletionItemKind` (§6's table).
    public static func tile(kind: Int?) -> Tile {
        switch kind {
        case 2: Tile(letter: "M", fill: blue)              // method
        case 3: Tile(letter: "f", fill: functionGreen)     // function
        case 4: Tile(letter: "I", fill: blue)              // initializer
        case 5, 10: Tile(letter: "P", fill: cyan)          // field, property
        case 6, 21: Tile(letter: "V", fill: green)         // variable, constant
        case 20: Tile(letter: "K", fill: caseGreen)        // enum case
        case 13: Tile(letter: "E", fill: orange)           // enum
        case 22: Tile(letter: "S", fill: purple)           // struct
        case 7: Tile(letter: "C", fill: purple)            // class
        case 8: Tile(letter: "Pr", fill: purple)           // protocol
        case 25: Tile(letter: "T", fill: aliasOrange)      // type parameter, type alias
        case 24: Tile(letter: "Op", fill: blue)            // operator
        case 9: Tile(letter: "K", fill: grey)              // module
        case 15: Tile(letter: "{}", fill: grey)            // snippet
        default: Tile(letter: nil, fill: grey)             // keywords (`self`), text
        }
    }

    /// Whether the detail pane shows for an item: only with a doc comment (§6).
    public static func showsDetail(documentation: String?) -> Bool { summary(documentation) != nil }

    // MARK: Rows

    /// A row's name, split where the dimmed part begins: "scaled" and
    /// "(by: Double)"; a name without arguments is all base.
    public static func labelParts(_ label: String) -> (base: String, dimmed: String) {
        guard let i = label.firstIndex(of: "(") else { return (label, "") }
        return (String(label[..<i]), String(label[i...]))
    }

    /// The items in the list's order: by name when nothing was typed
    /// (`wordIsEmpty`), otherwise as the server ranked them.
    public static func ordered(_ items: [CompletionItem], wordIsEmpty: Bool) -> [CompletionItem] {
        guard wordIsEmpty else { return items }
        return items.enumerated().sorted { a, b in
            let x = labelParts(a.element.label).base.lowercased(), y = labelParts(b.element.label).base.lowercased()
            if x != y { return x < y }
            if a.element.label != b.element.label { return a.element.label < b.element.label }
            return a.offset < b.offset
        }.map(\.element)
    }

    // MARK: Detail pane

    /// The declaration the detail pane shows: the server's own signature
    /// when its detail is one ("func scaled(by: Double) -> Circle"),
    /// otherwise built from the kind, the name and the type:
    /// "var radius: Double", "func scaled(by: Double) -> Circle".
    public static func declaration(label: String, detail: String?, kind: Int?) -> String {
        let d = (detail ?? "").trimmingCharacters(in: .whitespaces)
        let keywords = ["func ", "var ", "let ", "init", "case ", "class ", "struct ", "enum ", "protocol ", "typealias ", "actor "]
        if keywords.contains(where: { d.hasPrefix($0) }) { return d }
        switch kind {
        case 2, 3: return d.isEmpty || d == "Void" ? "func \(label)" : "func \(label) -> \(d)"
        case 4: return label.hasPrefix("init") ? label : "init\(labelParts(label).dimmed)"
        case 5, 10, 6: return d.isEmpty ? "var \(label)" : "var \(label): \(d)"
        case 21: return d.isEmpty ? "let \(label)" : "let \(label): \(d)"
        case 20: return "case \(label)"
        case 7: return "class \(label)"
        case 8: return "protocol \(label)"
        case 13: return "enum \(label)"
        case 22: return "struct \(label)"
        case 9: return "import \(label)"
        default: return d.isEmpty ? label : "\(label): \(d)"
        }
    }

    /// The summary under the declaration: the documentation's first
    /// paragraph as plain text (Markdown marks removed), or nil.
    public static func summary(_ documentation: String?) -> String? {
        guard let doc = documentation?.trimmingCharacters(in: .whitespacesAndNewlines), !doc.isEmpty else { return nil }
        let paragraph = doc.components(separatedBy: "\n\n").first ?? doc
        let flat = paragraph.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "``", with: "").replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "*", with: "")
            .trimmingCharacters(in: .whitespaces)
        return flat.isEmpty ? nil : flat
    }

    /// The accessibility name of an item's button: the label with its kind.
    public static func accessibilityLabel(label: String, kind: Int?) -> String {
        let word: String = switch kind {
        case 2: "Method"
        case 3: "Function"
        case 4: "Initializer"
        case 5, 10: "Property"
        case 6: "Variable"
        case 21: "Constant"
        case 20: "Enumeration Case"
        case 7: "Class"
        case 8: "Protocol"
        case 13: "Enumeration"
        case 22: "Structure"
        case 9: "Module"
        case 14: "Keyword"
        default: ""
        }
        return word.isEmpty ? label : "\(label), \(word)"
    }

    // MARK: An initializer call (§6)

    /// Whether the text before the caret ends in a type's name and "(":
    /// `Circle(` (a capitalised identifier, not a member after ".").
    public static func isTypeCall(lineBeforeCaret line: String) -> Bool {
        guard line.hasSuffix("(") else { return false }
        let head = line.dropLast()
        let name = head.reversed().prefix { $0.isLetter || $0.isNumber || $0 == "_" }
        guard let first = name.last, first.isUppercase else { return false }
        let before = head.dropLast(name.count).last
        return before != "."
    }

    /// The parameter lists shown after `Type(` instead of the completion
    /// list (§6): the server's initializer items, each labelled by its
    /// parameter list ("(radius: Double)").
    public static func parameterLists(_ items: [CompletionItem]) -> [CompletionItem] {
        items.filter { $0.kind == 4 || $0.label.hasPrefix("(") || $0.label.hasPrefix("init(") }.map { i in
            var x = i
            if x.label.hasPrefix("init(") { x.label = String(x.label.dropFirst(4)) }
            return x
        }
    }

    // MARK: Placement (fix round bug 8)

    /// The list's frame (list and detail pane together, `size`) for a word
    /// whose line spans `lineTop`…`lineBottom`, its names lined up at `x`,
    /// in an area with y growing downward: under the line when it fits
    /// there, above it when it does not and fits there, else on the side
    /// with more room, held inside the area; across, held inside too.
    public static func place(lineTop: Double, lineBottom: Double, x: Double, size: CGSize, area: CGRect, gap: Double = 2) -> (frame: CGRect, above: Bool) {
        let w = Double(size.width), h = Double(size.height)
        let below = Double(area.maxY) - (lineBottom + gap), over = (lineTop - gap) - Double(area.minY)
        let above = below < h && (over >= h || over > below)
        var y = above ? lineTop - gap - h : lineBottom + gap
        y = min(max(y, Double(area.minY)), max(Double(area.minY), Double(area.maxY) - h))
        let left = min(max(x, Double(area.minX)), max(Double(area.minX), Double(area.maxX) - w))
        return (CGRect(x: left, y: y, width: w, height: h), above)
    }

    /// The list's accessibility name.
    public static let accessibilityTitle = "Completions"
}
