import Foundation
import Observation
import YcodeIDECore

/// What the Linux Find navigator keeps beside the shared
/// `FindNavigatorModel` (P-053): the scope's inputs, a semantic kind's
/// result, the status after a replace, and the Replace history.
@MainActor
@Observable
public final class ShellFindNavigatorState {
    /// The files of the last workspace search (Current Find Results).
    public internal(set) var lastResultFiles: [String] = []
    /// A semantic kind's result (shown in place of the text matches).
    public internal(set) var semantic: SemanticFind.Result?
    /// "Replaced N occurrences in M files" after a replace, until the next search.
    public internal(set) var status: String?
    /// The Custom Scopes editor is open.
    public var isEditingScopes = false
    /// A file row selected in Replace mode (the outline's selection holds
    /// matches; a file row picks its matches for Replace).
    public var selectedFileRow: String?
    /// Replace's undo and redo across files.
    @ObservationIgnored public let history = ReplaceHistory()
    /// File texts read for regular-expression previews, per search.
    @ObservationIgnored var previewTexts: [String: String] = [:]

    public init() {}
}

/// The Find navigator of the Linux IDE (P-053; `navigators.md` §Find
/// navigator, "Ycode implementation"), as the macOS navigator works
/// (`FindNavigator.swift` of YcodeUI): Mode › Kind › Match with the "Aa"
/// case toggle, the query with its recent searches, the scope pop-up,
/// Replace mode with per-match checkboxes and previews, the semantic kinds
/// through the language server, and the count line.
extension WorkspaceShellModel {
    // MARK: Options

    /// The query the header describes for `text`. Symbols ▸ Definitions
    /// matches names containing the text; ▸ References the exact name.
    public func findQuery(_ text: String) -> FindQuery {
        let q = find.query
        if q.kind == .symbols {
            return FindQuery(text, kind: .symbols, match: q.symbolRole == .references ? .matchingWord : .containing,
                             ignoreCase: findIgnoreCase, symbolRole: q.symbolRole)
        }
        return FindQuery(text, kind: q.kind, match: q.match, ignoreCase: findIgnoreCase)
    }

    /// The Match pop-up's titles: Definitions and References for Symbols,
    /// the match styles otherwise.
    public var findMatchTitles: [String] {
        find.query.kind == .symbols ? FindQuery.SymbolRole.allCases.map(\.title) : FindQuery.Match.allCases.map(\.title)
    }

    /// The Match pop-up's selected index.
    public var findMatchIndex: Int { find.query.kind == .symbols ? find.query.symbolRole.rawValue : find.query.match.rawValue }

    /// Mode, kind, match and case as the pop-ups set them; a change runs
    /// the last search again.
    public func setFindOptions(mode: FindNavigatorModel.Mode? = nil, kind: FindQuery.Kind? = nil, match: Int? = nil, caseSensitive: Bool? = nil) {
        var q = find.query
        if let kind, kind.isAvailable, kind != q.kind {
            q.kind = kind
            // The Match pop-up's items change with Symbols: back to the first.
            q.match = .containing
            q.symbolRole = .definitions
        }
        if let match {
            if q.kind == .symbols { q.symbolRole = FindQuery.SymbolRole(rawValue: match) ?? .definitions } else { q.match = FindQuery.Match(rawValue: match) ?? .containing }
        }
        if let caseSensitive { findIgnoreCase = !caseSensitive }
        q.ignoreCase = findIgnoreCase
        find.query = q
        if let mode, mode != find.mode { find.setMode(mode) }
        if !findText.isEmpty { runFind() }
    }

    /// The query field's placeholder: the kind ("Text", "Regular Expression").
    public var findPlaceholder: String { find.query.kind.title }

    // MARK: Scope

    /// The scope menu's entries (`FindScopeMenu`).
    public var findScopeMenu: [FindScopeMenu.Entry] {
        let file = selection.flatMap { root.find(id: $0) }.flatMap { $0.isFile ? $0.path : nil } ?? document?.path
        let groups = file.map { FindScopeMenu.containingGroups(of: $0, in: session.model.root) } ?? []
        return FindScopeMenu.entries(hasResults: !findNav.lastResultFiles.isEmpty, groups: groups,
                                     customScopes: Preferences.shared.findCustomScopes)
    }

    /// "In Workspace", "In Open Files", …
    public var findScopeTitle: String { "In " + FindScopeMenu.title(find.scope, root: session.model.root) }

    /// A scope chosen: the last search runs in it.
    public func setFindScope(_ s: FindScope) {
        find.scope = s
        if !findText.isEmpty { runFind() }
    }

    /// Custom Scopes… saved: a removed scope in use falls back to the workspace.
    public func saveCustomFindScopes(_ scopes: [CustomFindScope]) {
        Preferences.shared.findCustomScopes = scopes.filter { !$0.name.isEmpty && !$0.rules.isEmpty }
        if case .custom(let n) = find.scope, !Preferences.shared.findCustomScopes.contains(where: { $0.name == n }) { setFindScope(.workspace) }
        findNav.isEditingScopes = false
    }

    // MARK: Recent searches

    public var findRecents: [String] { find.recent }
    public func clearFindRecents() { find.clearRecent() }
    /// A recent search chosen: back in the field, searched at once.
    public func chooseFindRecent(_ q: String) {
        findText = q
        runFind()
    }

    // MARK: Searching

    /// Unsaved editor text by path (searched instead of the files).
    var findBuffers: [String: String] {
        var out: [String: String] = [:]
        for p in editedPaths { if let t = openDocuments[p]?.buffer.text { out[p] = t } }
        return out
    }

    /// The files open in this window (the Open Files scope).
    var findOpenFiles: [String] { Array(openDocuments.keys).sorted() }

    /// Return in the query field: searches every file in scope (`FindEngine`),
    /// up to 1000 matches, rows filling in as files finish; a semantic kind
    /// asks the language server.
    public func runFind() {
        findTask?.cancel()
        findResultsTitle = nil
        callHierarchy.show(nil)
        findNav.semantic = nil
        findNav.status = nil
        findNav.previewTexts = [:]
        let text = findText
        let q = findQuery(text)
        find.query = q
        find.setReplacement(find.replacement)
        find.begin()
        findRows = []
        findSelection = nil
        isSearching = false
        guard !text.isEmpty else { return }
        find.noteRecent(text)
        isSearching = true
        if q.kind.isSemantic {
            let client = session.language?.client
            findTask = Task { [weak self] in
                let r = await SemanticFind.run(q, service: client)
                guard let self, !Task.isCancelled else { return }
                self.findNav.semantic = r
                self.isSearching = false
            }
            return
        }
        let resolver = FindScopeResolver(root: session.model.root, openFiles: findOpenFiles, currentResults: findNav.lastResultFiles,
                                         customScopes: Preferences.shared.findCustomScopes)
        let request = FindEngine.Request(query: q, files: resolver.candidates(for: find.scope), buffers: findBuffers)
        let scope = find.scope
        findTask = Task { [weak self] in
            for await event in FindEngine.stream(request) {
                guard let self, !Task.isCancelled else { return }
                switch event {
                case .file(let f):
                    self.find.append(f)
                    self.findRows = FindMatchRow.rows(self.find.results)
                case .finished(let s):
                    self.find.finish(s)
                    self.findRows = FindMatchRow.rows(self.find.results)
                    if scope != .currentResults { self.findNav.lastResultFiles = s.files.map(\.path) }
                    self.isSearching = false
                }
            }
        }
    }

    /// The count line: "Searching…", "N results in M files", a semantic
    /// result's message, or what a replace did.
    public var findStatusText: String {
        if let s = findNav.status { return s }
        if isSearching { return find.matchCount > 0 ? "Searching… " + find.countText : "Searching…" }
        if let r = findNav.semantic { return r.message ?? "" }
        return findCountText
    }

    /// A semantic result's rows: the heading, then its tree (files,
    /// symbols, matches), each with where it goes.
    public var semanticFindRows: [OutlineRow] {
        guard let r = findNav.semantic else { return [] }
        var out = [OutlineRow(id: "semantic", level: 0, title: r.heading, symbol: "magnifyingglass", tint: .accent, isBold: true,
                              isExpandable: true, isExpanded: true)]
        func add(_ n: FindResultNode, _ level: Int, _ id: String) {
            let symbol: String
            switch n.kind {
            case .file: symbol = WorkspaceChrome.fileSymbol(n.path ?? n.title)
            case .match: symbol = "text.magnifyingglass"
            case .heading: symbol = "magnifyingglass"
            case .symbol: symbol = "number.square"
            }
            out.append(OutlineRow(id: id, level: level, title: n.title, detail: n.kind == .file ? n.detail : nil, symbol: symbol,
                                  tint: n.kind == .match ? .secondary : .accent, isBold: n.kind == .file, isExpandable: !n.children.isEmpty,
                                  isExpanded: !n.children.isEmpty, lineLimit: n.kind == .match ? 2 : 1, opens: n.path != nil,
                                  detailIsSecondary: true))
            for (i, c) in n.children.enumerated() { add(c, level + 1, "\(id).\(i)") }
        }
        for (i, n) in r.nodes.enumerated() { add(n, 1, "semantic.\(i)") }
        return out
    }

    /// A semantic row chosen: its file at its line.
    public func openSemanticFindRow(_ id: String) {
        guard let r = findNav.semantic, id.hasPrefix("semantic.") else { return }
        var nodes = r.nodes
        var node: FindResultNode?
        for part in id.dropFirst("semantic.".count).split(separator: ".") {
            guard let i = Int(part), nodes.indices.contains(i) else { return }
            node = nodes[i]
            nodes = nodes[i].children
        }
        if let n = node, let p = n.path { open(p, line: n.line) }
    }

    // MARK: Stepping (Find ▸ Find Next / Previous in Workspace)

    /// The next (or previous) match across files, wrapping, selected and
    /// opened; nil without results.
    @discardableResult
    public func stepFindResult(forward: Bool) -> (path: String, match: WorkspaceSearch.Match)? {
        guard let hit = find.step(forward: forward), let c = find.cursor, findRows.indices.contains(c.file),
              findRows[c.file].matches.indices.contains(c.match) else { return nil }
        findSelection = findRows[c.file].matches[c.match].id
        return hit
    }

    // MARK: Replace

    /// Replace mode's plan (nil in Find mode or for a semantic kind).
    public var findPlan: ReplacePlan? { find.plan }

    /// The replacement field's text.
    public var findReplacement: String {
        get { find.replacement }
        set { find.setReplacement(newValue) }
    }

    /// A result row's place in the results: (file, match) — match nil for a file row.
    public func findIndex(of id: String) -> (file: Int, match: Int?)? {
        for (fi, f) in findRows.enumerated() {
            if f.id == id { return (fi, nil) }
            if let m = f.matches.firstIndex(where: { $0.id == id }) { return (fi, m) }
        }
        return nil
    }

    /// A checkbox's state: on, off, or nil for a file with some matches checked.
    public func findInclusion(_ id: String) -> Bool?? {
        guard let plan = find.plan, let idx = findIndex(of: id), plan.files.indices.contains(idx.file) else { return .none }
        let inc = plan.files[idx.file].included
        if let m = idx.match { return .some(inc.indices.contains(m) ? inc[m] : false) }
        return inc.allSatisfy { $0 } ? .some(true) : (inc.contains(true) ? .some(nil) : .some(false))
    }

    /// Includes or leaves out a match (or a file's matches) in Replace.
    public func setFindInclusion(_ on: Bool, id: String) {
        guard let idx = findIndex(of: id) else { return }
        find.plan?.setIncluded(on, file: idx.file, match: idx.match)
    }

    /// The replacement a checked match shows (a regular expression's
    /// template filled in from the file's text).
    public func findReplacementPreview(file: Int, match: Int) -> String? {
        guard let plan = find.plan, plan.files.indices.contains(file), plan.files[file].matches.indices.contains(match) else { return nil }
        guard plan.query.kind == .regularExpression else { return plan.replacement }
        let path = plan.files[file].path
        if findNav.previewTexts[path] == nil { findNav.previewTexts[path] = currentText(of: path) ?? "" }
        return plan.replacementText(for: plan.files[file].matches[match], in: findNav.previewTexts[path] ?? "")
    }

    /// How Replace reads and writes: an open file changes in its editor
    /// (unsaved, one undo step), any other on disk.
    var findReplaceIO: ReplaceIO {
        ReplaceIO(read: { [weak self] p in self?.currentText(of: p) }, write: { [weak self] p, text in
            guard let self else { return false }
            if let d = self.openDocuments[p] {
                guard !d.buffer.isReadOnly else { return false }
                let len = (d.buffer.text as NSString).length
                d.buffer.replace(NSRange(location: 0, length: len), with: text)
                self.syncEdited(d)
                return true
            }
            do { try text.write(toFile: p, atomically: true, encoding: .utf8) } catch { return false }
            self.session.language?.fileChangedOnDisk(URL(fileURLWithPath: p))
            return true
        })
    }

    /// Replace All: every checked match.
    @discardableResult
    public func replaceAllFindMatches() -> ReplaceTransaction? {
        guard let plan = find.plan, plan.includedCount > 0 else { return nil }
        return performFindReplace(plan)
    }

    /// Replace: the checked matches of the selected row (a file row stands
    /// for its matches).
    @discardableResult
    public func replaceSelectedFindMatches() -> ReplaceTransaction? {
        guard var plan = find.plan, let id = findSelection ?? findNav.selectedFileRow, let picked = findIndex(of: id) else { return nil }
        for f in plan.files.indices {
            for m in plan.files[f].matches.indices where !(f == picked.file && (picked.match == nil || picked.match == m)) {
                plan.setIncluded(false, file: f, match: m)
            }
        }
        guard plan.includedCount > 0 else { return nil }
        return performFindReplace(plan)
    }

    func performFindReplace(_ plan: ReplacePlan) -> ReplaceTransaction {
        let t = plan.apply(findReplaceIO)
        findNav.history.record(t)
        rerunAfterFindReplace()
        let files = t.changes.count
        findNav.status = "Replaced \(t.replacedCount) occurrence\(t.replacedCount == 1 ? "" : "s") in \(files) file\(files == 1 ? "" : "s")"
            + (t.stale.isEmpty ? "" : "; \(t.stale.count) changed since the search")
        return t
    }

    /// Undo of the last Replace: every file restored at once.
    @discardableResult
    public func undoFindReplace() -> ReplaceHistory.Outcome {
        let o = findNav.history.undo(findReplaceIO)
        rerunAfterFindReplace()
        return o
    }

    @discardableResult
    public func redoFindReplace() -> ReplaceHistory.Outcome {
        let o = findNav.history.redo(findReplaceIO)
        rerunAfterFindReplace()
        return o
    }

    /// The results follow the files after a replace or its undo (the
    /// status line stays).
    func rerunAfterFindReplace() {
        guard !findText.isEmpty, find.query.kind.isTextual else { return }
        let status = findNav.status
        runFind()
        findNav.status = status
    }

    /// Whether Replace (the selected row) and Replace All can act.
    public var canReplaceSelectedFindMatches: Bool { find.plan != nil && (findSelection ?? findNav.selectedFileRow) != nil }
    public var canReplaceAllFindMatches: Bool { (find.plan?.includedCount ?? 0) > 0 }

    // MARK: Find menu (Find and Replace in Workspace…, Next / Previous in Workspace)

    /// Find ▸ Find and Replace in Workspace… (⌥⇧⌘F): Replace mode, searching
    /// for the selection.
    public func showFindAndReplaceInWorkspace() {
        if find.mode != .replace { find.setMode(.replace) }
        if let b = editor?.buffer, !b.selection.isEmpty { findText = b.selectedText }
        showFindInWorkspace()
        if !findText.isEmpty { runFind() }
    }
}

/// Find navigator ▸ In … ▸ Custom Scopes… (the editor sheet's model): the
/// saved scopes; the selected one's name, "Match All | Any of the following
/// rules" and its rules; Cancel and Save. The macOS editor's behaviour
/// (`FindScopeEditorController`): a new scope is "Scope" (then "Scope 2",
/// …) with the rule Extension is swift; Add Rule adds Name contains "".
public struct FindScopeDraft: Equatable, Sendable {
    public var scopes: [CustomFindScope]
    public var selected: Int?

    public init(scopes: [CustomFindScope]) {
        self.scopes = scopes
        selected = scopes.isEmpty ? nil : 0
    }

    public mutating func addScope() {
        var n = 1
        while scopes.contains(where: { $0.name == (n == 1 ? "Scope" : "Scope \(n)") }) { n += 1 }
        scopes.append(CustomFindScope(name: n == 1 ? "Scope" : "Scope \(n)", rules: [.init(.extension, .is, "swift")]))
        selected = scopes.count - 1
    }

    public mutating func removeSelectedScope() {
        guard let i = selected else { return }
        scopes.remove(at: i)
        selected = scopes.isEmpty ? nil : min(i, scopes.count - 1)
    }

    public mutating func addRule() {
        guard let i = selected else { return }
        scopes[i].rules.append(.init(.name, .contains, ""))
    }

    public mutating func removeRule(_ r: Int) {
        guard let i = selected, scopes[i].rules.indices.contains(r) else { return }
        scopes[i].rules.remove(at: r)
    }

    /// The rule rows as shown: "Extension is swift".
    public var ruleTitles: [String] {
        guard let i = selected else { return [] }
        return scopes[i].rules.map { "\($0.field.title) \($0.op.title) \($0.value)" }
    }
}
