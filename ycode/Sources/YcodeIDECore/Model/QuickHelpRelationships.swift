import Foundation

/// Quick Help's title and Relationships (P-082, `specs/ide/parity-inventory.md`;
/// `specs/ide/popovers.md` §4 item 5): the bold name carries a function's
/// argument labels ("scaled(by:)"), and a type's popover ends with
/// **Relationships** ▸ **Conforms To** and its protocols in monospaced type.
public enum QuickHelpRelationships {
    static let typeIntroducers: Set<String> = ["struct", "class", "enum", "protocol", "actor", "extension"]

    /// The protocols (and a class's superclass) a type declares, from its
    /// declaration and from the type's declarations and extensions in
    /// `file` (a project source; never an SDK interface). Empty for a
    /// symbol that is not a type.
    public static func conformances(declaration: String, file: String?) -> [String] {
        guard let (kind, name) = typeName(in: declaration) else { return [] }
        var out = inheritance(in: declaration, typeName: name)
        if let file, !file.hasSuffix(".swiftinterface"), file.hasSuffix(".swift"),
           let text = try? String(contentsOfFile: file, encoding: .utf8), text.utf8.count < 2_000_000 {
            out += conformances(of: name, in: text)
        }
        _ = kind
        var seen = Set<String>()
        return out.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The introducer and the name of a type declaration ("struct", "Circle").
    static func typeName(in declaration: String) -> (String, String)? {
        let words = declaration.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).map(String.init)
        guard let i = words.firstIndex(where: { typeIntroducers.contains($0) && $0 != "extension" }), i + 1 < words.count else { return nil }
        let name = String(words[i + 1].prefix { $0.isLetter || $0.isNumber || $0 == "_" })
        return name.isEmpty ? nil : (words[i], name)
    }

    /// The names after the type's ":" up to `where` or "{".
    static func inheritance(in declaration: String, typeName name: String) -> [String] {
        let flat = declaration.replacingOccurrences(of: "\n", with: " ")
        guard let nameRange = flat.range(of: name) else { return [] }
        var rest = flat[nameRange.upperBound...]
        // Generic parameters first: `Box<T: Equatable>`.
        if rest.first == "<" {
            var depth = 0
            var end = rest.startIndex
            for i in rest.indices {
                if rest[i] == "<" { depth += 1 }
                if rest[i] == ">" { depth -= 1; if depth == 0 { end = rest.index(after: i); break } }
            }
            rest = rest[end...]
        }
        let trimmed = rest.drop(while: { $0 == " " })
        guard trimmed.first == ":" else { return [] }
        var clause = String(trimmed.dropFirst())
        for stop in [" where ", "{"] { if let r = clause.range(of: stop) { clause = String(clause[..<r.lowerBound]) } }
        return clause.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Conformances declared for `name` in `source`: on its own declaration
    /// lines and on `extension name: …` lines.
    static func conformances(of name: String, in source: String) -> [String] {
        var out: [String] = []
        for line in source.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard !t.hasPrefix("//"), t.contains(name), t.contains(":") else { continue }
            let words = t.split(separator: " ").map(String.init)
            guard let i = words.firstIndex(where: { typeIntroducers.contains($0) }), i + 1 < words.count else { continue }
            let declared = String(words[i + 1].prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." })
            guard declared == name || declared.hasSuffix("." + name) else { continue }
            out += inheritance(in: t, typeName: declared)
        }
        return out
    }

    /// The name as Quick Help's title shows it: a function, initializer or
    /// subscript with its argument labels ("scaled(by:)", "init(radius:)"),
    /// by the jump bar's rule (`SymbolScanner.Symbol.displayName`, B6-TABS);
    /// other symbols by name.
    public static func title(declaration: String, fallback: String) -> String {
        let u = Array(declaration.utf16)
        let ns = declaration as NSString
        let pattern = try? NSRegularExpression(pattern: #"\b(func)\s+([^\s(<]+)|\b(init|subscript)(?=\s*[?!]?\s*[(<])"#)
        guard let m = pattern?.firstMatch(in: declaration, range: NSRange(location: 0, length: ns.length)) else { return fallback }
        let isFunc = m.range(at: 1).location != NSNotFound
        let nameRange = isFunc ? m.range(at: 2) : m.range(at: 3)
        let name = ns.substring(with: nameRange)
        let symbol = SymbolScanner.Symbol(kind: isFunc ? .function : .initializer, name: name, line: 0,
                                          labels: SymbolScanner.argumentLabels(in: u, after: NSMaxRange(nameRange)))
        return symbol.displayName
    }
}

extension QuickHelpDocument {
    /// The bold title: a function's name with its argument labels.
    public var displayTitle: String { isModule ? title : QuickHelpRelationships.title(declaration: declaration, fallback: title) }

    /// The heading of the Relationships section and its one subsection.
    public static let relationshipsTitle = "Relationships"
    public static let conformsToTitle = "Conforms To"
}
