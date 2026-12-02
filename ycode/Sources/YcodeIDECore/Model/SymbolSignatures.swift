import Foundation

/// Swift argument labels for the jump bar (P-075): the reference names a
/// function "insert(_:)", "totalArea(of:)" and an initializer "init(x:y:)",
/// as Swift spells a function's full name: each parameter's external label
/// ("_" when it has none) followed by a colon.
extension SymbolScanner {
    /// The labels of the parameter clause that follows `offset` in `u` (the
    /// file's UTF-16 with comments and strings blanked): "(_:of:)", "()" for
    /// no parameters; nil when no clause follows before a `{`, `;` or `=`.
    /// A generic clause (`<T: Equatable>`) and a failable initializer's `?`
    /// or `!` may come first.
    static func argumentLabels(in u: [UInt16], after offset: Int) -> String? {
        guard offset >= 0, offset <= u.count else { return nil }
        let lt = UInt16(UInt8(ascii: "<")), gt = UInt16(UInt8(ascii: ">")), lp = UInt16(UInt8(ascii: "(")), rp = UInt16(UInt8(ascii: ")"))
        let lb = UInt16(UInt8(ascii: "[")), rb = UInt16(UInt8(ascii: "]")), lc = UInt16(UInt8(ascii: "{")), rc = UInt16(UInt8(ascii: "}"))
        let comma = UInt16(UInt8(ascii: ",")), colon = UInt16(UInt8(ascii: ":"))
        var i = offset
        // Up to the clause's "(": spaces, "?" / "!", a generic clause.
        var angle = 0
        while i < u.count {
            let c = u[i]
            if c == lt { angle += 1 } else if c == gt { angle = max(0, angle - 1) } else if c == lp && angle == 0 { break }
            else if angle == 0, ![32, 9, 10, 13, UInt16(UInt8(ascii: "?")), UInt16(UInt8(ascii: "!"))].contains(c) { return nil }
            i += 1
        }
        guard i < u.count, u[i] == lp else { return nil }
        i += 1
        // The parameters: split at top-level commas; each one's text before
        // its first top-level colon names it.
        var depth = 0
        var params: [[UInt16]] = [[]]
        var head = true   // before the parameter's colon
        while i < u.count {
            let c = u[i]
            if c == lp || c == lb || c == lc || c == lt { depth += 1 }
            if c == rp || c == rb || c == rc || c == gt {
                if depth == 0 && c == rp { break }
                depth = max(0, depth - 1)
            }
            if depth == 0 && c == comma { params.append([]); head = true; i += 1; continue }
            if depth == 0 && c == colon { head = false }
            if head { params[params.count - 1].append(c) }
            i += 1
        }
        guard i < u.count else { return nil }
        var labels: [String] = []
        for p in params {
            let words = String(decoding: p, as: UTF16.self).split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" })
            guard let first = words.first else { continue }
            labels.append(String(first))
        }
        return "(" + labels.map { $0 + ":" }.joined() + ")"
    }
}
