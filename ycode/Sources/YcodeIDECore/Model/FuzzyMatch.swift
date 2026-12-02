import Foundation

/// Fuzzy matching for Open Quickly. See `specs/ide/open-quickly.md`.
public enum FuzzyMatch {
    /// A score when every query character appears in `candidate` in order
    /// (ignoring case), else nil. Higher is better: matches at the start,
    /// at word starts (after `/ . _ -` or a lower→upper case change) and in
    /// runs score more; long candidates score slightly less.
    public static func score(_ query: String, _ candidate: String) -> Int? {
        let q = Array(query.lowercased().filter { !$0.isWhitespace })
        guard !q.isEmpty else { return 0 }
        let c = Array(candidate)
        let lower = c.map { Character($0.lowercased()) }
        var score = 0, qi = 0, run = 0
        var last: Int?
        for (i, ch) in lower.enumerated() where qi < q.count {
            guard ch == q[qi] else { run = 0; continue }
            var s = 1
            if i == 0 { s += 8 }
            else {
                let prev = c[i - 1]
                if "/._- ".contains(prev) { s += 6 }
                else if prev.isLowercase && c[i].isUppercase { s += 5 }
            }
            if let l = last, l == i - 1 { run += 1; s += 3 * run } else { run = 0 }
            score += s
            last = i
            qi += 1
        }
        guard qi == q.count else { return nil }
        return score * 10 - c.count
    }

    public struct Candidate: Equatable, Sendable {
        public enum Kind: String, Sendable { case file, symbol }
        public var title: String
        /// Shown under the title: the folder for files, the file for symbols.
        public var detail: String
        public var path: String
        public var line: Int?
        public var kind: Kind
        public var symbolKind: SymbolScanner.Symbol.Kind?
        /// A file's place in the project: the project's name, then its
        /// groups (Open Quickly's second line, "GlassScroll › GlassScroll";
        /// council round 9, row 215).
        public var groupPath: [String] = []
        /// From the SDK, not the project (P-087, `OpenQuicklySDK`): the
        /// breadcrumb is its module.
        public var isSDK = false
    }

    /// The candidates whose title holds `query`'s characters in order
    /// (ASCII case folded): a fast pass before scoring a large set.
    public static func prefiltered(_ query: String, _ candidates: [Candidate]) -> [Candidate] {
        let q = Array(query.lowercased().utf8.filter { $0 != 32 })
        guard !q.isEmpty else { return candidates }
        return candidates.filter { c in
            var i = 0
            for b in c.title.utf8 {
                let l = b >= 65 && b <= 90 ? b + 32 : b
                if l == q[i] { i += 1; if i == q.count { return true } }
            }
            return false
        }
    }

    /// The names a file's row shows above it: the containers' (without
    /// their extension) and the groups' and folders', outermost first.
    static func groupPaths(in root: NavigatorNode) -> [ObjectIdentifier: [String]] {
        var out: [ObjectIdentifier: [String]] = [:]
        func walk(_ n: NavigatorNode, _ trail: [String]) {
            if n.kind == .file { out[ObjectIdentifier(n)] = trail; return }
            let name = n.kind == .container ? (n.name as NSString).deletingPathExtension : n.name
            for c in n.children { walk(c, trail + [name]) }
        }
        walk(root, [])
        return out
    }

    /// Files and declarations (with members) of a workspace tree.
    public static func candidates(in root: NavigatorNode) -> [Candidate] {
        var out: [Candidate] = []
        let trails = groupPaths(in: root)
        for f in root.allFiles {
            guard let path = f.path else { continue }
            out.append(Candidate(title: f.name, detail: (path as NSString).deletingLastPathComponent, path: path, kind: .file,
                                 groupPath: trails[ObjectIdentifier(f)] ?? []))
            let lang = SourceTokenizer.Language(fileName: f.name)
            guard lang.isCode, let text = try? String(contentsOfFile: path, encoding: .utf8) else { continue }
            func add(_ s: SymbolScanner.Symbol) {
                out.append(Candidate(title: s.name, detail: f.name, path: path, line: s.line, kind: .symbol, symbolKind: s.kind))
                s.children.forEach(add)
            }
            SymbolScanner.symbols(in: text, language: lang).forEach(add)
        }
        return out
    }

    /// The best `limit` candidates for `query`; ties keep files first.
    public static func search(_ query: String, in candidates: [Candidate], limit: Int = 20) -> [Candidate] {
        var scored: [(candidate: Candidate, score: Int)] = []
        for c in candidates {
            if let s = score(query, c.title) { scored.append((c, s)) }
        }
        scored.sort { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.candidate.isSDK != b.candidate.isSDK { return !a.candidate.isSDK }   // the project first (P-087)
            return a.candidate.kind == .file && b.candidate.kind != .file
        }
        return scored.prefix(limit).map { $0.candidate }
    }
}
