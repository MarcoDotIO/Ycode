import Foundation
import YcodeBuild
import YcodeEditorKit
import YcodeIDECore

/// The Editor menu's text commands the Linux editor lacked (P-061, P-077,
/// `specs/ide/parity-inventory.md`), done as the macOS IDE does them with
/// the same `TextCommands`: Editor ▸ Selection (Select All Symbols, Split
/// Selection By Lines, Balance Delimiters, Select Column Up / Down), Edit
/// All in Scope, Editor ▸ Structure's Re-Indent, Reformat To Width, Format
/// to Multiple Lines and Add Documentation, Edit ▸ Duplicate, Editor ▸
/// Font Size, Editor ▸ Fix All Issues, Editor ▸ Show Completions and
/// Find ▸ Select Next / Previous Occurrence. Each edit is
/// one undo step named as on macOS. The menu reaches them through the
/// editor-action hook (`editorActionState`, `performEditorAction`).
extension WorkspaceShellModel {
    static let editingCommandActions: Set<String> = [
        "selectAllSymbols:", "editAllInScope:", "splitSelectionByLines:", "balanceDelimiters:", "selectColumnUp:", "selectColumnDown:",
        "reindent:", "reformatToWidth:", "formatToMultipleLines:", "addDocumentation:", "duplicateSelection:",
        "increaseFontSize:", "decreaseFontSize:", "resetFontSize:", "selectNextOccurrence:", "selectPreviousOccurrence:",
        "fixAllIssues:", "complete:",
    ]

    /// The language the open file is edited as.
    var editingLanguage: SourceTokenizer.Language {
        editor.map { SourceTokenizer.Language(fileName: URL(fileURLWithPath: $0.path).lastPathComponent) } ?? .plain
    }

    /// The source font's size now (the setting, else the theme's).
    static var sourceFontSize: Double { Preferences.shared.sourceFontSize ?? Preferences.shared.theme.fontSize }

    /// Whether one of these commands applies now; nil = not one of them.
    public func editingCommandState(_ action: String) -> (enabled: Bool, checked: Bool)? {
        guard Self.editingCommandActions.contains(action) else { return nil }
        let hasFile = editor != nil && structuredEditor == nil
        let editable = hasFile && editor?.readOnlyReason == nil
        let size = Self.sourceFontSize, range = Preferences.fontSizeRange
        switch action {
        case "increaseFontSize:": return (size < range.upperBound, false)
        case "decreaseFontSize:": return (size > range.lowerBound, false)
        case "resetFontSize:": return (Preferences.shared.sourceFontSize != nil, false)
        case "splitSelectionByLines:": return (hasFile && editor?.buffer.selection.isEmpty == false, false)
        case "reindent:", "reformatToWidth:", "formatToMultipleLines:", "duplicateSelection:": return (editable, false)
        case "addDocumentation:": return (editable && (editingLanguage == .swift || editingLanguage.isCFamily), false)
        case "fixAllIssues:": return (editable && !fixIts().isEmpty, false)
        case "complete:": return (editable && editor?.viewState is EditorViewActions, false)
        default: return (hasFile, false)
        }
    }

    /// Performs one of these commands; false when it is not one of them
    /// or changed nothing.
    @discardableResult
    public func performEditingCommand(_ action: String) -> Bool {
        guard editingCommandState(action)?.enabled == true else { return false }
        switch action {
        case "increaseFontSize:": stepFontSize(+1)
        case "decreaseFontSize:": stepFontSize(-1)
        case "resetFontSize:": Preferences.shared.sourceFontSize = nil
        case "complete:": (editor?.viewState as? EditorViewActions)?.showCompletions()
        default:
            guard let b = editor?.buffer else { return false }
            return performTextCommand(action, on: b)
        }
        return true
    }

    private func stepFontSize(_ delta: Double) {
        let r = Preferences.fontSizeRange
        let new = min(r.upperBound, max(r.lowerBound, Self.sourceFontSize.rounded() + delta))
        Preferences.shared.sourceFontSize = new == Preferences.shared.theme.fontSize ? nil : new
    }

    private func performTextCommand(_ action: String, on b: EditorBuffer) -> Bool {
        let text = b.text, sel = b.selection.nsRange, language = editingLanguage
        let p = Preferences.shared
        func change(_ c: TextChange?, _ name: String) -> Bool {
            guard let c, !b.isReadOnly else { return false }
            b.replace(c.range, with: c.replacement, selection: EditorSelection(c.selection), actionName: name)
            return true
        }
        switch action {
        case "selectAllSymbols:", "editAllInScope:":
            let found = TextCommands.occurrences(in: text, at: sel.location, language: language)
            guard !found.isEmpty else { return false }
            let primary = found.first { $0.location <= sel.location && sel.location <= NSMaxRange($0) }
            b.setSelections(ranges: found, primary: primary)
        case "splitSelectionByLines:":
            let parts = TextCommands.splitByLines(in: text, selection: sel)
            guard parts.count > 1 else { return false }
            b.setSelections(ranges: parts)
        case "balanceDelimiters:":
            guard let r = TextCommands.balance(in: text, selection: sel, language: language) else { return false }
            b.setSelection(EditorSelection(r))
        case "selectColumnUp:", "selectColumnDown:":
            let up = action == "selectColumnUp:"
            let current = b.selectionRanges
            guard let edge = up ? current.first : current.last,
                  let o = TextCommands.columnOffset(in: text, from: edge.location, up: up) else { return false }
            let carets = current.map { NSRange(location: $0.location, length: 0) } + [NSRange(location: o, length: 0)]
            b.setSelections(ranges: carets, primary: NSRange(location: o, length: 0))
        case "selectNextOccurrence:", "selectPreviousOccurrence:":
            return selectOccurrence(forward: action == "selectNextOccurrence:", in: b)
        case "reindent:":
            return change(TextCommands.reindent(in: text, selection: sel, language: language, unit: p.indentUnit, tabWidth: p.tabWidth,
                                                document: language == .plain ? nil : b.document), "Re-Indent")
        case "reformatToWidth:":
            return change(TextCommands.reformatToWidth(in: text, selection: sel, column: p.pageGuideColumn), "Reformat To Width")
        case "formatToMultipleLines:":
            return change(TextCommands.formatToMultipleLines(in: text, caret: sel.location, language: language, unit: p.indentUnit),
                          "Format to Multiple Lines")
        case "addDocumentation:":
            return change(TextCommands.addDocumentation(in: text, caretLine: b.caretLine), "Add Documentation")
        case "duplicateSelection:":
            return change(Self.duplicate(text, sel), "Duplicate")
        case "fixAllIssues:":
            return applyFixIts(fixIts(), to: b)
        default:
            return false
        }
        return true
    }

    /// The fix-its of the open file's issues, each once (Editor ▸ Fix All
    /// Issues, as the macOS window's `fixAllIssues`).
    func fixIts() -> [Diagnostic.FixIt] {
        guard let path = editor.map({ URL(fileURLWithPath: $0.path).standardizedFileURL.path }) else { return [] }
        var seen = Set<Diagnostic.FixIt>()
        return session.displayedIssues
            .filter { $0.location.map { URL(fileURLWithPath: $0.file).standardizedFileURL.path } == path }
            .flatMap(\.fixIts)
            .filter { seen.insert($0).inserted }
    }

    /// Applies fix-its (1-based lines and columns) as one step, "Refactor"
    /// as on macOS; overlapping ones after the first are left out.
    private func applyFixIts(_ fixes: [Diagnostic.FixIt], to b: EditorBuffer) -> Bool {
        let doc = b.document
        func offset(_ line: Int, _ column: Int) -> Int {
            let n = min(max(line - 1, 0), max(doc.lineCount - 1, 0))
            let r = doc.lineRange(n)
            return min(r.lowerBound + max(column - 1, 0), r.upperBound)
        }
        var edits: [(range: NSRange, replacement: String)] = []
        for f in fixes {
            let a = offset(f.start.line, f.start.column), z = max(a, offset(f.end.line, f.end.column))
            let r = NSRange(location: a, length: z - a)
            guard !edits.contains(where: { NSIntersectionRange($0.range, r).length > 0 || $0.range.location == r.location }) else { continue }
            edits.append((r, f.replacement))
        }
        guard !edits.isEmpty, !b.isReadOnly else { return false }
        b.replaceAll(edits, actionName: "Refactor")
        return true
    }

    /// Edit ▸ Duplicate (⌘D): the selection, or the caret's line, again
    /// right after it, as the macOS editor duplicates.
    static func duplicate(_ text: String, _ sel: NSRange) -> TextChange {
        let ns = text as NSString
        if sel.length > 0 {
            return TextChange(range: NSRange(location: NSMaxRange(sel), length: 0), replacement: ns.substring(with: sel),
                              selection: NSRange(location: NSMaxRange(sel), length: sel.length))
        }
        let line = ns.lineRange(for: sel)
        var copy = ns.substring(with: line)
        let at = NSMaxRange(line)
        if !copy.hasSuffix("\n") { copy = "\n" + copy }
        let newLineStart = copy.hasPrefix("\n") ? at + 1 : at
        return TextChange(range: NSRange(location: at, length: 0), replacement: copy,
                          selection: NSRange(location: newLineStart + sel.location - line.location, length: 0))
    }

    /// Select Next / Previous Occurrence (⌥⌘E): the next occurrence of the
    /// selected text (exact case) added to the selections; with only an
    /// insertion point, the word around it is selected first.
    private func selectOccurrence(forward: Bool, in b: EditorBuffer) -> Bool {
        let ns = b.text as NSString
        let ranges = b.selectionRanges.filter { $0.length > 0 }
        guard let anchor = forward ? ranges.last : ranges.first else {
            let w = b.wordRange(at: b.caret)
            guard !w.isEmpty else { return false }
            b.setSelection(EditorSelection(anchor: w.lowerBound, head: w.upperBound))
            return true
        }
        let needle = ns.substring(with: anchor)
        var all: [NSRange] = []
        var from = 0
        while from < ns.length {
            let r = ns.range(of: needle, options: [.literal], range: NSRange(location: from, length: ns.length - from))
            guard r.location != NSNotFound else { break }
            all.append(r)
            from = r.location + max(1, r.length)
        }
        let free = all.filter { !ranges.contains($0) }
        guard !free.isEmpty else { return false }
        let next: NSRange
        if forward {
            let end = ranges.map { NSMaxRange($0) }.max() ?? 0
            next = free.first { $0.location >= end } ?? free[0]
        } else {
            let start = ranges.map(\.location).min() ?? 0
            next = free.last { NSMaxRange($0) <= start } ?? free[free.count - 1]
        }
        b.setSelections(ranges: ranges + [next], primary: next)
        return true
    }
}

/// What the open file's editor view does for the menu (the Linux editor's
/// controller, kept as the document's `viewState`).
@MainActor
public protocol EditorViewActions: AnyObject {
    /// Editor ▸ Show Completions (⌃Space).
    func showCompletions()
}
