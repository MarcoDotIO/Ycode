import Foundation

/// Open Quickly beyond the project (P-087, `specs/ide/parity-inventory.md`):
/// the SDK's symbols and headers too, each with its module as the
/// breadcrumb ("Combine ⟩ Publishers" for `Count`, "usr ⟩ include" for
/// `count.h`); and a file grouped with its same-named symbol in one row
/// ("1 Alternate").
///
/// The SDK is read at run time from the machine's own SDK (macOS: the
/// selected SDK's module interfaces and headers; Linux: the toolchain's
/// interfaces and the system headers). Nothing of it is stored in Ycode.
public enum OpenQuicklySDK {
    /// Whether Open Quickly searches the SDK. Off in test processes (their
    /// results must not depend on the machine's SDK); tests that cover the
    /// SDK turn it on with a fixed `Index`.
    nonisolated(unsafe) public static var isEnabled: Bool = {
        let name = ProcessInfo.processInfo.processName
        return !(name == "xctest" || name.contains("swiftpm-testing-helper") || name.hasSuffix("PackageTests") || name.hasSuffix(".xctest"))
    }()

    /// The SDK's candidates now (nil while they load; the first call starts
    /// reading them). `ready` runs on the main queue once they are read.
    public static func current(ready: @escaping @MainActor @Sendable () -> Void = {}) -> [FuzzyMatch.Candidate] {
        guard isEnabled else { return [] }
        if let c = Index.shared.cached { return c }
        Index.shared.load(roots: { defaultRoots(sdkPath: macSDKPath()) }) { _ in DispatchQueue.main.async { MainActor.assumeIsolated { ready() } } }
        return []
    }

    /// The macOS SDK's path (`xcrun --sdk macosx --show-sdk-path`); nil on Linux.
    public static func macSDKPath() -> String? {
        #if os(macOS)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        p.arguments = ["--sdk", "macosx", "--show-sdk-path"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let s = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return p.terminationStatus == 0 && !s.isEmpty ? s : nil
        #else
        return nil
        #endif
    }

    /// The most interface bytes read (all modules together).
    public static let byteBudget = 160_000_000
    /// The most headers listed.
    public static let headerBudget = 20_000

    /// The places to read for this machine: interface roots and header roots.
    public struct Roots: Equatable, Sendable {
        public var interfaces: [String]
        public var headers: [String]
        /// Folders of `.framework` bundles whose `Headers` are listed
        /// ("NSString.h" under SDK › Frameworks › Foundation, §12).
        public var frameworks: [String]
        public init(interfaces: [String], headers: [String], frameworks: [String] = []) {
            self.interfaces = interfaces
            self.headers = headers
            self.frameworks = frameworks
        }
    }

    /// The default roots: macOS's SDK (`sdkPath`), or the Linux toolchain
    /// beside `swiftc` and the system's headers.
    public static func defaultRoots(sdkPath: String?) -> Roots {
        #if os(macOS)
        guard let sdk = sdkPath else { return Roots(interfaces: [], headers: []) }
        return Roots(interfaces: [sdk + "/System/Library/Frameworks", sdk + "/usr/lib/swift"], headers: [sdk + "/usr/include"],
                     frameworks: [sdk + "/System/Library/Frameworks"])
        #else
        var interfaces: [String] = []
        if let swiftc = which("swiftc") {
            let usr = ((swiftc as NSString).resolvingSymlinksInPath as NSString).deletingLastPathComponent + "/.."
            interfaces.append((usr as NSString).standardizingPath + "/lib/swift/linux")
        }
        return Roots(interfaces: interfaces, headers: ["/usr/include"])
        #endif
    }

    static func which(_ tool: String) -> String? {
        for dir in (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":") {
            let p = "\(dir)/\(tool)"
            if FileManager.default.isExecutableFile(atPath: p) { return p }
        }
        return nil
    }

    // MARK: Candidates

    /// Every SDK candidate under `roots`: one interface per module (the
    /// host's architecture first), its public declarations; and the headers.
    public static func candidates(roots: Roots) -> [FuzzyMatch.Candidate] {
        var out: [FuzzyMatch.Candidate] = []
        var budget = byteBudget
        for (module, path) in interfaces(under: roots.interfaces) {
            guard budget > 0, let data = FileManager.default.contents(atPath: path) else { continue }
            budget -= data.count
            guard let text = String(data: data, encoding: .utf8) else { continue }
            out += declarations(inInterface: text, module: module, path: path)
        }
        out += frameworkHeaders(under: roots.frameworks)
        out += headers(under: roots.headers)
        return out
    }

    /// One `.swiftinterface` per module: "Combine" → its file.
    static func interfaces(under roots: [String]) -> [(module: String, path: String)] {
        let fm = FileManager.default
        var seen = Set<String>()
        var out: [(String, String)] = []
        #if arch(arm64)
        let preferred = ["arm64e-apple-macos", "arm64-apple-macos", "aarch64-unknown-linux-gnu"]
        #else
        let preferred = ["x86_64-apple-macos", "x86_64-unknown-linux-gnu"]
        #endif
        func pick(_ dir: String) -> String? {
            guard let files = try? fm.contentsOfDirectory(atPath: dir) else { return nil }
            let public_ = files.filter { $0.hasSuffix(".swiftinterface") && !$0.contains(".private.") && !$0.contains(".package.") }
            for p in preferred { if let f = public_.first(where: { $0.hasPrefix(p + ".") }) { return dir + "/" + f } }
            return public_.sorted().first.map { dir + "/" + $0 }
        }
        for root in roots {
            guard let entries = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for e in entries.sorted() {
                var module = "", dir = ""
                if e.hasSuffix(".framework") {
                    module = (e as NSString).deletingPathExtension
                    dir = "\(root)/\(e)/Modules/\(module).swiftmodule"
                } else if e.hasSuffix(".swiftmodule") {
                    module = (e as NSString).deletingPathExtension
                    dir = "\(root)/\(e)"
                } else {
                    continue
                }
                guard !module.hasPrefix("_"), seen.insert(module).inserted, let f = pick(dir) else { continue }
                out.append((module, f))
            }
        }
        return out
    }

    /// The public declarations of a module interface, with the module and
    /// the enclosing types as the breadcrumb.
    public static func declarations(inInterface text: String, module: String, path: String) -> [FuzzyMatch.Candidate] {
        typealias Kind = SymbolScanner.Symbol.Kind
        let introducers: [String: Kind] = ["class": .class, "struct": .struct, "enum": .enum, "protocol": .protocol, "actor": .actor,
                                           "typealias": .typealias, "func": .function, "var": .property, "let": .property,
                                           "case": .enumCase, "macro": .macro, "extension": .extension]
        var out: [FuzzyMatch.Candidate] = []
        // The enclosing declarations' names; nil for a brace that is not one.
        var stack: [String?] = []
        var lineNumber = 0
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            lineNumber += 1
            let line = raw.drop(while: { $0 == " " || $0 == "\t" })
            var name: String?
            var kind: Kind?
            if line.hasPrefix("public ") || line.hasPrefix("open ") || line.hasPrefix("extension ") || line.hasPrefix("@") || (line.hasPrefix("case ") && stack.last != nil) {
                let words = line.split(whereSeparator: { $0 == " " || $0 == "(" || $0 == ":" || $0 == "<" || $0 == "{" })
                if let i = words.firstIndex(where: { introducers[String($0)] != nil }), i + 1 < words.count {
                    kind = introducers[String(words[i])]
                    let n = words[i + 1].prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "." }
                    name = n.isEmpty ? nil : String(n)
                }
            }
            let crumbs = [module] + stack.compactMap { $0 }.flatMap { $0.split(separator: ".").map(String.init) }.filter { $0 != module }
            if let kind, let name, kind != .extension, !name.hasPrefix("_") {
                out.append(FuzzyMatch.Candidate(title: name, detail: crumbs.joined(separator: " › "), path: path, line: lineNumber,
                                                kind: .symbol, symbolKind: kind, groupPath: crumbs, isSDK: true))
            }
            let opens = line.filter { $0 == "{" }.count, closes = line.filter { $0 == "}" }.count
            if opens > closes {
                let owner = kind.map { [.class, .struct, .enum, .protocol, .actor, .extension].contains($0) } == true ? name : nil
                stack.append(owner)
                for _ in 1..<(opens - closes) { stack.append(nil) }
            } else if closes > opens {
                stack.removeLast(min(stack.count, closes - opens))
            }
        }
        return out
    }

    /// The 1-based line of `@interface <name>` in a header, if any.
    public static func interfaceLine(inHeader path: String, name: String) -> Int? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        var n = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            n += 1
            let t = line.drop(while: { $0 == " " || $0 == "\t" })
            guard t.hasPrefix("@interface ") else { continue }
            let word = t.dropFirst("@interface ".count).prefix { $0.isLetter || $0.isNumber || $0 == "_" }
            if word == name { return n }
        }
        return nil
    }

    /// A framework's headers (an Objective-C class opens its header, §12):
    /// "NSString.h" with SDK › Frameworks › Foundation as its breadcrumb.
    static func frameworkHeaders(under roots: [String]) -> [FuzzyMatch.Candidate] {
        let fm = FileManager.default
        var out: [FuzzyMatch.Candidate] = []
        for root in roots {
            for e in ((try? fm.contentsOfDirectory(atPath: root)) ?? []).sorted() where e.hasSuffix(".framework") {
                let name = (e as NSString).deletingPathExtension
                let dir = "\(root)/\(e)/Headers"
                for h in ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).sorted() where h.hasSuffix(".h") && out.count < headerBudget {
                    out.append(FuzzyMatch.Candidate(title: h, detail: "SDK › Frameworks › \(name)", path: dir + "/" + h, kind: .file,
                                                    groupPath: ["SDK", "Frameworks", name], isSDK: true))
                }
            }
        }
        return out
    }

    /// The headers under the roots ("count.h"), their folders as the breadcrumb.
    static func headers(under roots: [String]) -> [FuzzyMatch.Candidate] {
        var out: [FuzzyMatch.Candidate] = []
        for root in roots {
            guard let walker = FileManager.default.enumerator(atPath: root) else { continue }
            let base = Array((root as NSString).pathComponents.suffix(2))
            while let rel = walker.nextObject() as? String, out.count < headerBudget {
                guard rel.hasSuffix(".h") else { continue }
                let crumbs = base + (rel as NSString).deletingLastPathComponent.split(separator: "/").map(String.init)
                out.append(FuzzyMatch.Candidate(title: (rel as NSString).lastPathComponent, detail: crumbs.joined(separator: " › "),
                                                path: root + "/" + rel, kind: .file, groupPath: crumbs, isSDK: true))
            }
        }
        return out
    }

    // MARK: Loading once per process

    /// The SDK's candidates, read once in the background (they take a few
    /// seconds); `cached` is nil until then.
    public final class Index: @unchecked Sendable {
        public static let shared = Index()
        private let lock = NSLock()
        private var value: [FuzzyMatch.Candidate]?
        private var loading = false
        private var waiters: [@Sendable ([FuzzyMatch.Candidate]) -> Void] = []

        public var cached: [FuzzyMatch.Candidate]? { lock.withLock { value } }

        /// Reads the roots once; `done` gets the candidates (at once when read).
        public func load(roots: @escaping @Sendable () -> Roots, done: @escaping @Sendable ([FuzzyMatch.Candidate]) -> Void = { _ in }) {
            let start: Bool = lock.withLock {
                if let value { _ = value; return false }
                waiters.append(done)
                if loading { return false }
                loading = true
                return true
            }
            if let v = cached { return done(v) }
            guard start else { return }
            DispatchQueue.global(qos: .utility).async {
                let c = OpenQuicklySDK.candidates(roots: roots())
                let ws: [@Sendable ([FuzzyMatch.Candidate]) -> Void] = self.lock.withLock {
                    self.value = c
                    self.loading = false
                    defer { self.waiters = [] }
                    return self.waiters
                }
                ws.forEach { $0(c) }
            }
        }

        /// Tests: a fixed set.
        public func set(_ c: [FuzzyMatch.Candidate]?) { lock.withLock { value = c } }
    }
}

/// Open Quickly's rows: a result and the alternates grouped under it
/// (P-087: a file and its same-named symbol, "1 Alternate").
public struct OpenQuicklyResultRow: Equatable, Sendable {
    public var candidate: FuzzyMatch.Candidate
    public var alternates: [FuzzyMatch.Candidate]

    public init(candidate: FuzzyMatch.Candidate, alternates: [FuzzyMatch.Candidate] = []) {
        self.candidate = candidate
        self.alternates = alternates
    }

    /// "1 Alternate", "2 Alternates"; nil without any.
    public var alternatesText: String? {
        alternates.isEmpty ? nil : "\(alternates.count) Alternate\(alternates.count == 1 ? "" : "s")"
    }

    /// The ranked results as rows: a project file and the symbols of the
    /// same name declared in it share one row, the file's, at the
    /// better-ranked one's place.
    public static func group(_ results: [FuzzyMatch.Candidate]) -> [OpenQuicklyResultRow] {
        var rows: [OpenQuicklyResultRow] = []
        var at: [String: Int] = [:]
        for c in results {
            let key = c.isSDK ? nil : c.path + "\u{0}" + (c.kind == .file ? (c.title as NSString).deletingPathExtension : c.title)
            if let key, let i = at[key] {
                // The file leads its row; its symbol is the alternate.
                if c.kind == .file, rows[i].candidate.kind != .file {
                    rows[i].alternates.insert(rows[i].candidate, at: 0)
                    rows[i].candidate = c
                } else {
                    rows[i].alternates.append(c)
                }
            } else {
                if let key { at[key] = rows.count }
                rows.append(OpenQuicklyResultRow(candidate: c))
            }
        }
        return rows
    }

    /// The project's results then the SDK's, ranked together (ties keep
    /// the project first), grouped.
    public static func search(_ query: String, project: [FuzzyMatch.Candidate], sdk: [FuzzyMatch.Candidate], limit: Int = 20) -> [OpenQuicklyResultRow] {
        let q = query.filter { !$0.isWhitespace }
        // The SDK is large: only for two characters or more, and only
        // candidates that hold the query's characters in order.
        let sdkMatches = q.count < 2 ? [] : FuzzyMatch.prefiltered(q, sdk)
        var ranked = FuzzyMatch.search(query, in: project + sdkMatches, limit: limit * 2)
        // Fix round 2 (§12): an exact file name ("NSString" for NSString.h,
        // "Counter" for Counter.swift) or an exact type name ranks first,
        // the project's before the SDK's.
        let exact = ranked.filter { isExact($0, q) }.sorted { !$0.isSDK && $1.isSDK }
        ranked = exact + ranked.filter { !isExact($0, q) }
        // An Objective-C class's header opens at its @interface.
        ranked = ranked.map { c in
            guard c.isSDK, c.kind == .file, c.line == nil, c.title.hasSuffix(".h"), isExact(c, q) else { return c }
            var x = c
            x.line = OpenQuicklySDK.interfaceLine(inHeader: c.path, name: (c.title as NSString).deletingPathExtension)
            return x
        }
        return Array(group(ranked).prefix(limit))
    }

    /// The candidate's name is the query: a file's name without its
    /// extension (or with it), or a type's name. Case-sensitive first,
    /// then ignoring case.
    static func isExact(_ c: FuzzyMatch.Candidate, _ q: String) -> Bool {
        let types: Set<SymbolScanner.Symbol.Kind> = [.class, .struct, .enum, .protocol, .actor, .typealias, .interface]
        let name = c.kind == .file ? (c.title as NSString).deletingPathExtension : c.title
        guard c.kind == .file || c.symbolKind.map(types.contains) == true else { return false }
        return name.caseInsensitiveCompare(q) == .orderedSame || c.title.caseInsensitiveCompare(q) == .orderedSame
    }
}
