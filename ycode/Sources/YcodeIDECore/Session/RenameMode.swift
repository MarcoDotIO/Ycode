import Foundation
import YcodeLanguage

/// Refactor ▸ Rename… as a refactoring mode (P-085, `specs/ide/parity-inventory.md`;
/// `specs/ide/refactoring.md` §Rename): the editor gives way to excerpts of
/// every file with an occurrence, over a bar of scope toggles — All (n),
/// Code, File Names, Comments, Strings, Other, each with its count — and
/// Cancel and Rename. The new name is typed once; every included excerpt
/// shows it. Rename applies the included occurrences: code through the
/// language server, the textual ones (comments, strings, other files) as
/// text edits, and a file named after the symbol is renamed.
///
/// The mode's layout in detail is still to be observed (its metrics are
/// `RenameModeMetrics`, one constant each).
public struct RenameMode: Equatable, Sendable {
    /// Where an occurrence is.
    public enum Scope: Int, CaseIterable, Sendable, Hashable {
        case code, fileNames, comments, strings, other

        public var title: String {
            switch self {
            case .code: "Code"
            case .fileNames: "File Names"
            case .comments: "Comments"
            case .strings: "Strings"
            case .other: "Other"
            }
        }

        /// Included when the mode opens before its occurrences are known:
        /// the symbol itself. Once they are, every scope with occurrences
        /// starts included, under All (`editor-depth-observed.md` §5).
        public static let defaultIncluded: Set<Scope> = [.code, .fileNames]
    }

    public struct Occurrence: Equatable, Sendable {
        public var path: String
        /// UTF-16 range of the name in the file's text (for a file name: in
        /// the file's name).
        public var range: NSRange
        /// 1-based.
        public var line: Int
        public var scope: Scope
    }

    /// An excerpt: a file's lines around its occurrences.
    public struct Excerpt: Equatable, Sendable {
        public struct Line: Equatable, Sendable {
            /// 1-based.
            public var number: Int
            public var text: String
            /// The occurrences on the line: UTF-16 ranges in `text`, with their scopes.
            public var marks: [(range: NSRange, scope: Scope)]

            public static func == (a: Line, b: Line) -> Bool {
                a.number == b.number && a.text == b.text && a.marks.map(\.range) == b.marks.map(\.range) && a.marks.map(\.scope) == b.marks.map(\.scope)
            }
        }

        public var path: String
        public var name: String { (path as NSString).lastPathComponent }
        public var lines: [Line]
        /// Occurrences in the file that the scopes include.
        public var count: Int
    }

    public var oldName: String
    public var newName: String
    public var occurrences: [Occurrence]
    public var included: Set<Scope> = Scope.defaultIncluded
    /// Files whose header checkbox is off (§5): none of their occurrences change.
    public var excludedFiles: Set<String> = []
    /// Files whose excerpts are folded under their header's disclosure triangle.
    public var collapsedFiles: Set<String> = []
    /// The files' texts (as they were when the mode opened).
    public var texts: [String: String]
    /// The symbol the mode renames: its file and place (the server's rename).
    public var symbolPath: String?
    public var symbolPosition: Position?
    /// The name the server knows the symbol by (a function's compound name).
    public var compoundName: String?

    /// - Parameters:
    ///   - code: the server's occurrences of the symbol (its rename edits'
    ///     ranges, or its references), by file.
    ///   - files: the workspace's text files (path → text) searched for
    ///     the name in comments, strings and other files.
    public init(oldName: String, code: [String: [NSRange]], files: [String: String]) {
        self.oldName = oldName
        newName = oldName
        texts = files
        var out: [Occurrence] = []
        for (path, text) in files.sorted(by: { $0.key < $1.key }) {
            let index = LineIndex(text)
            let codeRanges = Set((code[path] ?? []).map { "\($0.location):\($0.length)" })
            for r in code[path] ?? [] {
                out.append(Occurrence(path: path, range: r, line: index.position(at: r.location).line + 1, scope: .code))
            }
            let language = SyntaxLanguage(fileName: (path as NSString).lastPathComponent)
            let tokens = language == .plain ? [] : SourceTokenizer(language: language).tokens(in: text)
            for r in Self.wordRanges(of: oldName, in: text) where !codeRanges.contains("\(r.location):\(r.length)") {
                let scope: Scope
                if language == .plain || !language.isCode {
                    scope = .other
                } else if let t = tokens.first(where: { NSIntersectionRange($0.range, r).length == r.length }) {
                    switch t.kind {
                    case .comment, .docComment: scope = .comments
                    case .string: scope = .strings
                    default: continue   // code the server did not name: another symbol of the same spelling
                    }
                } else {
                    continue
                }
                out.append(Occurrence(path: path, range: r, line: index.position(at: r.location).line + 1, scope: scope))
            }
            let base = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            if base == oldName {
                out.append(Occurrence(path: path, range: NSRange(location: 0, length: (oldName as NSString).length), line: 0, scope: .fileNames))
            }
        }
        occurrences = out
        included = Set(Scope.allCases.filter { s in out.contains { $0.scope == s } })
    }

    /// Whole-word occurrences of `name` (letters, digits and `_` are word characters).
    public static func wordRanges(of name: String, in text: String) -> [NSRange] {
        guard !name.isEmpty else { return [] }
        let ns = text as NSString
        var out: [NSRange] = []
        var from = 0
        func isWord(_ c: unichar) -> Bool {
            guard let s = Unicode.Scalar(c) else { return false }
            return CharacterSet.alphanumerics.contains(s) || c == 95
        }
        while from < ns.length {
            let r = ns.range(of: name, options: .literal, range: NSRange(location: from, length: ns.length - from))
            guard r.location != NSNotFound else { break }
            let before = r.location == 0 || !isWord(ns.character(at: r.location - 1))
            let after = NSMaxRange(r) >= ns.length || !isWord(ns.character(at: NSMaxRange(r)))
            if before && after { out.append(r) }
            from = NSMaxRange(r)
        }
        return out
    }

    // MARK: Scopes

    public func count(_ s: Scope) -> Int { occurrences.filter { $0.scope == s }.count }
    /// Whether an occurrence changes: its scope is included and its file checked.
    func applies(_ o: Occurrence) -> Bool { included.contains(o.scope) && !excludedFiles.contains(o.path) }

    /// All (n): the occurrences the included scopes hold.
    public var includedCount: Int { occurrences.filter(applies).count }

    /// A file header's checkbox (§5).
    public mutating func toggleFile(_ path: String) {
        if excludedFiles.contains(path) { excludedFiles.remove(path) } else { excludedFiles.insert(path) }
    }

    /// A file header's disclosure triangle (§5).
    public mutating func toggleCollapsed(_ path: String) {
        if collapsedFiles.contains(path) { collapsedFiles.remove(path) } else { collapsedFiles.insert(path) }
    }

    /// "All (12)", "Code (8)"…
    public var allTitle: String { "All (\(includedCount))" }
    public func title(_ s: Scope) -> String { "\(s.title) (\(count(s)))" }

    /// A scope toggle: on or off (a scope without occurrences stays off).
    public mutating func toggle(_ s: Scope) {
        if included.contains(s) { included.remove(s) } else if count(s) > 0 { included.insert(s) }
    }

    /// All: every scope with occurrences on (§5: All is the mode's first,
    /// selected scope).
    public mutating func toggleAll() {
        included = Set(Scope.allCases.filter { count($0) > 0 })
    }

    public var isAllIncluded: Bool { included.isSuperset(of: Scope.allCases.filter { count($0) > 0 }) }

    /// Whether the new name can be applied: a valid identifier that differs.
    public var canRename: Bool {
        let n = newName
        guard n != oldName, let first = n.unicodeScalars.first, !CharacterSet.decimalDigits.contains(first) else { return false }
        return n.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || $0 == "_" }
    }

    // MARK: Excerpts

    /// The files with included occurrences, each its lines around them
    /// (`RenameModeMetrics.contextLines` before and after, overlaps merged).
    public var excerpts: [Excerpt] {
        // A file stays listed with its checkbox off (its count is then 0).
        let byFile = Dictionary(grouping: occurrences.filter { included.contains($0.scope) }, by: \.path)
        return byFile.keys.sorted().compactMap { path in
            let occ = byFile[path]!
            guard let text = texts[path] else { return nil }
            let lines = text.components(separatedBy: "\n")
            let index = LineIndex(text)
            var numbers = Set<Int>()
            for o in occ where o.scope != .fileNames {
                let lo = max(1, o.line - RenameModeMetrics.contextLines), hi = min(lines.count, o.line + RenameModeMetrics.contextLines)
                if lo <= hi { numbers.formUnion(lo...hi) }
            }
            let shown = numbers.sorted().map { n -> Excerpt.Line in
                let start = index.offset(of: Position(line: n - 1, character: 0))
                let marks = occ.filter { $0.line == n && $0.scope != .fileNames }
                    .map { (range: NSRange(location: $0.range.location - start, length: $0.range.length), scope: $0.scope) }
                return Excerpt.Line(number: n, text: lines[n - 1], marks: marks)
            }
            return Excerpt(path: path, lines: collapsedFiles.contains(path) ? [] : shown, count: excludedFiles.contains(path) ? 0 : occ.count)
        }
    }

    /// The occurrence the name is typed into (§5: outlined, the name
    /// selected): the code occurrence at the symbol's place when known
    /// (`symbolPath`, `symbolOffset`), else the first code occurrence, else
    /// the first occurrence shown.
    public var activeOccurrence: Occurrence? {
        let shown = occurrences.filter { applies($0) && $0.scope != .fileNames }
        if let path = symbolPath, let at = symbolOffset,
           let o = shown.first(where: { canonicalEqual($0.path, path) && $0.scope == .code && $0.range.location <= at && at <= NSMaxRange($0.range) }) {
            return o
        }
        return shown.first { $0.scope == .code } ?? shown.first
    }

    /// The symbol's UTF-16 offset in `symbolPath` (where the caret was).
    public var symbolOffset: Int?

    func canonicalEqual(_ a: String, _ b: String) -> Bool { a == b || Self.canonical(a) == Self.canonical(b) }

    /// An excerpt line split around the active occurrence: the text before
    /// it, then after it (with the new name in place of the line's other
    /// marks and their ranges in `after`); nil when the line has no active
    /// occurrence.
    public func activeSplit(_ line: Excerpt.Line, path: String) -> (before: String, after: String, afterMarks: [NSRange])? {
        guard let a = activeOccurrence, canonicalEqual(a.path, path), a.line == line.number,
              let lineStart = texts[path].map({ LineIndex($0).offset(of: Position(line: line.number - 1, character: 0)) }) else { return nil }
        let local = a.range.location - lineStart
        let ns = line.text as NSString
        guard local >= 0, local + a.range.length <= ns.length else { return nil }
        let rest = Excerpt.Line(number: line.number, text: ns.substring(from: local + a.range.length),
                                marks: line.marks.filter { $0.range.location >= local + a.range.length }
                                    .map { (range: NSRange(location: $0.range.location - local - a.range.length, length: $0.range.length), scope: $0.scope) })
        let p = preview(rest)
        return (ns.substring(to: local), p.text, p.marks)
    }

    /// A line as shown with the new name in place of each mark.
    public func preview(_ line: Excerpt.Line) -> (text: String, marks: [NSRange]) {
        let ns = NSMutableString(string: line.text)
        var marks: [NSRange] = []
        var shift = 0
        let new = (newName as NSString).length
        for m in line.marks.sorted(by: { $0.range.location < $1.range.location }) {
            let r = NSRange(location: m.range.location + shift, length: m.range.length)
            guard NSMaxRange(r) <= ns.length else { continue }
            ns.replaceCharacters(in: r, with: newName)
            marks.append(NSRange(location: r.location, length: new))
            shift += new - m.range.length
        }
        return (ns as String, marks)
    }

    // MARK: Applying

    /// The textual edits (comments, strings, other files) of the included
    /// scopes, by file: each range with the new name. Code is renamed by
    /// the server; file names by `fileRenames`.
    public var textEdits: [String: [(range: NSRange, newText: String)]] {
        let textual = occurrences.filter { applies($0) && [.comments, .strings, .other].contains($0.scope) }
        return Dictionary(grouping: textual, by: \.path).mapValues { $0.map { ($0.range, newName) } }
    }

    /// Files to rename: (old path, new path).
    public var fileRenames: [(from: String, to: String)] {
        guard included.contains(.fileNames) else { return [] }
        return occurrences.filter { $0.scope == .fileNames && !excludedFiles.contains($0.path) }.map { o in
            let dir = (o.path as NSString).deletingLastPathComponent, ext = (o.path as NSString).pathExtension
            return (o.path, dir + "/" + newName + (ext.isEmpty ? "" : "." + ext))
        }
    }

    /// `text` with `edits` made (last first).
    public static func apply(_ edits: [(range: NSRange, newText: String)], to text: String) -> String {
        let ns = NSMutableString(string: text)
        for e in edits.sorted(by: { $0.range.location > $1.range.location }) where NSMaxRange(e.range) <= ns.length {
            ns.replaceCharacters(in: e.range, with: e.newText)
        }
        return ns as String
    }

    /// The code occurrences in a server's edit (its ranges in each file's text).
    /// Only the ranges that spell `baseName` count (a function's rename also
    /// edits its argument labels). The server's paths are matched to the
    /// texts' with symbolic links resolved (`/var` against `/private/var`).
    public static func codeRanges(_ edit: WorkspaceEdit, texts: [String: String], baseName: String? = nil) -> [String: [NSRange]] {
        var out: [String: [NSRange]] = [:]
        let keys = textKeys(texts)
        for url in edit.files {
            guard let path = keys[canonical(url.path)], let text = texts[path] else { continue }
            let ns = text as NSString
            let ranges = TextEditApplication.ranges(edit.changes[url] ?? [], in: text).map(\.range)
                .filter { baseName == nil || (NSMaxRange($0) <= ns.length && ns.substring(with: $0) == baseName) }
            if !ranges.isEmpty { out[path, default: []] += ranges }
        }
        return out
    }

    /// References as code ranges (the fallback when the server's rename
    /// gives nothing): each location's start, `baseName` long.
    public static func codeRanges(_ refs: [Location], texts: [String: String], baseName: String) -> [String: [NSRange]] {
        var out: [String: [NSRange]] = [:]
        let keys = textKeys(texts)
        let n = (baseName as NSString).length
        for l in refs {
            guard let path = keys[canonical(l.url.path)], let text = texts[path] else { continue }
            let s = LineIndex(text).offset(of: l.start)
            let r = NSRange(location: s, length: n)
            if NSMaxRange(r) <= (text as NSString).length, (text as NSString).substring(with: r) == baseName, !(out[path] ?? []).contains(r) {
                out[path, default: []].append(r)
            }
        }
        return out
    }

    /// The symbol's base name and the name the server knows it by: a
    /// function's prepareRename placeholder is its compound name
    /// ("greet(times:)"); the text it covers is the base name ("greet").
    public static func names(placeholder: String?, rangeText: String) -> (base: String, compound: String) {
        let base = rangeText.isEmpty ? String((placeholder ?? "").prefix { $0 != "(" }) : rangeText
        return (base, placeholder ?? base)
    }

    /// The new name for the server: a compound name keeps its labels when
    /// only the base name was typed ("welcome" → "welcome(times:)").
    public static func serverName(_ newName: String, compound: String) -> String {
        guard !newName.contains("("), let open = compound.firstIndex(of: "(") else { return newName }
        return newName + compound[open...]
    }

    /// The whole-word occurrences of `name` in `text` that are code (not in
    /// a comment or a string).
    public static func codeWordRanges(of name: String, in text: String, fileName: String) -> [NSRange] {
        let language = SyntaxLanguage(fileName: fileName)
        let tokens = language == .plain ? [] : SourceTokenizer(language: language).tokens(in: text)
        return wordRanges(of: name, in: text).filter { r in
            !tokens.contains { [.comment, .docComment, .string].contains($0.kind) && NSIntersectionRange($0.range, r).length == r.length }
        }
    }

    static func canonical(_ path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path }

    static func textKeys(_ texts: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        for k in texts.keys { out[canonical(k)] = k }
        return out
    }

    public static func == (a: RenameMode, b: RenameMode) -> Bool {
        a.oldName == b.oldName && a.newName == b.newName && a.occurrences == b.occurrences && a.included == b.included
            && a.excludedFiles == b.excludedFiles && a.collapsedFiles == b.collapsedFiles
    }

    /// Whether a server edit's file is one the mode changes (its checkbox on).
    public func includesFile(_ url: URL) -> Bool {
        let c = Self.canonical(url.path)
        return !excludedFiles.contains { Self.canonical($0) == c }
    }
}

/// The mode's metrics (its layout is still to be observed: best evidence,
/// one constant each).
public enum RenameModeMetrics {
    /// The bar of scope toggles and the buttons.
    public static let barHeight = 44.0
    /// The row under it with the new name (before §5 was observed).
    public static let nameRowHeight = 36.0
    /// The mode's jump bar (§5: "Rename › No Selection") and its height.
    public static let jumpBarTitle = "Rename \u{203A} No Selection"
    public static let jumpBarHeight = 28.0
    /// The in-place field's room beyond the name (its caret and outline).
    public static let nameMargin = 8.0
    /// The in-place field's width for `name` in a monospaced face of
    /// `advance` points per character (the Linux IDE's measure).
    public static func nameFieldWidth(_ name: String, advance: Double) -> Double { Double(max(1, name.count)) * advance + nameMargin }
    /// Lines shown around each occurrence.
    public static let contextLines = 1
    /// An excerpt's file header.
    public static let fileHeaderHeight = 28.0
    /// One excerpt line.
    public static let lineHeight = 18.0
    /// Space between two files' excerpts.
    public static let fileSpacing = 12.0
    /// The excerpts' inset from the mode's sides.
    public static let sideInset = 20.0
    /// The scope toggles' height and corners (capsules).
    public static let toggleHeight = 24.0
    /// The name field's width.
    public static let nameFieldWidth = 220.0
    /// The text files searched for comments, strings and other files: at
    /// most this many, each at most `maxFileBytes`.
    public static let maxFiles = 2_000
    public static let maxFileBytes = 1_000_000
    /// Text files that are not code (the Other scope).
    public static let otherExtensions: Set<String> = ["md", "txt", "plist", "strings", "json", "yml", "yaml", "xcconfig", "xcstrings", "html"]
}

extension RenameMode {
    /// The workspace's text files under `root` for the mode: source files
    /// and `otherExtensions`, with `override` (open editors' texts) first.
    public static func workspaceTexts(root: NavigatorNode, override: [String: String]) -> [String: String] {
        var out = override
        for f in root.allFiles.prefix(RenameModeMetrics.maxFiles) {
            guard let path = f.path, out[path] == nil else { continue }
            let ext = (path as NSString).pathExtension.lowercased()
            let language = SyntaxLanguage(fileName: f.name)
            guard language.isCode || RenameModeMetrics.otherExtensions.contains(ext) else { continue }
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: path), (attrs[.size] as? Int ?? 0) <= RenameModeMetrics.maxFileBytes,
                  let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            out[path] = text
        }
        return out
    }
}
