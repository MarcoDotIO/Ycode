import Foundation
import Testing
@testable import YcodeIDECore
import YcodeLanguage

/// Beta 6's editor overlays, shared by both IDEs (B6-OVERLAYS): the find
/// bar (P-079), the completion list (P-081, P-206), Quick Help's title and
/// Relationships (P-082), Open Quickly's SDK results and alternates (P-087)
/// and the rename mode (P-085).
@Suite struct B6OverlaysTests {
    // MARK: P-079

    @Test func findBarControlsAndCount() {
        #expect(FindBarMode.allCases.map(\.title) == ["Find", "Replace"])
        #expect(FindBarMatchStyle.allCases.map(\.title) == ["Contains", "Matches Word", "Starts With", "Ends With"])
        #expect(FindBarCount.text(query: "x", matches: 48) == "48 matches")
        #expect(FindBarCount.text(query: "x", matches: 1) == "1 match")
        #expect(FindBarCount.text(query: "x", matches: 0) == "0 matches")
        #expect(FindBarCount.text(query: "", matches: 3) == "")
        for s in FindBarMatchStyle.allCases { #expect(FindBarMatchStyle(s.applied(to: .init())) == s) }
        // Tab walks the bar and comes round; Shift-Tab goes back.
        #expect(FindBarControl.tabOrder(replace: false) == [.query, .matchCase, .matchStyle, .stepper, .done, .mode])
        #expect(FindBarControl.done.next(replace: true) == .replacement)
        #expect(FindBarControl.mode.next(replace: false) == .query)
        #expect(FindBarControl.query.next(replace: false, backward: true) == .mode)
    }

    @Test func findBarSlideTimings() {
        let i = FindBarMetrics.slideIn, r = FindBarMetrics.replaceRowSlide, o = FindBarMetrics.slideOut
        #expect(abs(i.duration - 0.110) < 0.001 && i.start == 0.134 && i.bezier == .easeOut)
        #expect(abs(r.duration - 0.183) < 0.001 && r.start == 0.076)
        #expect(abs(o.duration - 0.200) < 0.001 && o.start == 0.060)
        #expect(FindBarMetrics.curve(from: 0, to: 32) == i && FindBarMetrics.curve(from: 32, to: 60) == r && FindBarMetrics.curve(from: 60, to: 0) == o)
        #expect(FindBarMetrics.height(replace: false) == 32 && FindBarMetrics.height(replace: true) == 60)
    }

    @Test func insertPattern() {
        let a = FindBarPattern.insert(.digit, into: "a.b", at: 3, wasRegularExpression: false)
        #expect(a.query == "a\\.b\\d" && a.caret == 6)
        let b = FindBarPattern.insert(.startOfLine, into: "x", at: 0, wasRegularExpression: true)
        #expect(b.query == "^x" && b.caret == 1)
    }

    // MARK: P-081

    @Test func completionLookAndOrder() {
        let L = CompletionListLayout.self
        #expect(L.width == 247 && L.rowHeight == 22 && L.fill(dark: true) == 0x262626 && L.detailFill(dark: true) == 0x2C2C2C && L.maxRows == 9)
        // §6's tiles.
        #expect([3, 4, 6, 20, 13, 22].map { L.tile(kind: $0).letter } == ["f", "I", "V", "K", "E", "S"])
        #expect(L.tile(kind: 13).fill == 0xFFA914 && L.tile(kind: 4).fill == 0x3B92D4 && L.tile(kind: 6).fill == 0x39C54E)
        #expect(L.showsDetail(documentation: "A doc.") && !L.showsDetail(documentation: nil))
        #expect(L.tile(kind: 10).letter == "P" && L.tile(kind: 10).fill == L.cyan)
        #expect(L.tile(kind: 2).letter == "M" && L.tile(kind: 2).fill == L.blue)
        #expect(L.tile(kind: 14).letter == nil && L.tile(kind: 14).fill == L.grey)
        #expect(L.labelParts("scaled(by: Double)") == ("scaled", "(by: Double)"))
        let items = ["self", "radius", "area", "scaled(by: Double)"].map { CompletionItem(label: $0, insertText: $0) }
        #expect(L.ordered(items, wordIsEmpty: true).map(\.label) == ["area", "radius", "scaled(by: Double)", "self"])
        #expect(L.ordered(items, wordIsEmpty: false).map(\.label) == items.map(\.label))
        #expect(L.declaration(label: "radius", detail: "Double", kind: 10) == "var radius: Double")
        #expect(L.declaration(label: "scaled(by: Double)", detail: "Circle", kind: 2) == "func scaled(by: Double) -> Circle")
        #expect(L.summary("The `area`.\n\nMore.") == "The area.")
        #expect(L.accessibilityLabel(label: "area", kind: 10) == "area, Property")
        #expect(L.detailHeight(summaryLines: 0) == 31 && L.detailHeight(summaryLines: 9) == 31 + 4 + 42)
    }

    @MainActor
    @Test func completionModelOrdersAnEmptyWord() {
        var m = CompletionModel()
        let items = ["self", "radius", "area"].map { CompletionItem(label: $0, insertText: $0) }
        m.reset(items: items, wordStart: 0, prefix: "")
        #expect(m.visible.map(\.label) == ["area", "radius", "self"])
        m.reset(items: items, wordStart: 0, prefix: "r")
        #expect(m.visible.map(\.label) == ["radius", "area"])
    }

    // MARK: P-082

    @Test func quickHelpTitleAndRelationships() throws {
        #expect(QuickHelpRelationships.title(declaration: "func scaled(by factor: Double) -> Circle", fallback: "scaled") == "scaled(by:)")
        #expect(QuickHelpRelationships.title(declaration: "init(radius: Double, _ x: Int)", fallback: "init") == "init(radius:_:)")
        #expect(QuickHelpRelationships.title(declaration: "var initialValue: Int", fallback: "initialValue") == "initialValue")
        #expect(QuickHelpRelationships.inheritance(in: "struct Box<T: Equatable>: Shape, Sendable where T: Hashable", typeName: "Box") == ["Shape", "Sendable"])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("b6-qh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = dir.appendingPathComponent("Circle.swift")
        try "struct Circle: Shape {\n}\nextension Circle: Equatable, CustomStringConvertible {}\n".write(to: f, atomically: true, encoding: .utf8)
        let doc = QuickHelpDocument(hover: "```swift\nstruct Circle\n```", file: f.path)
        #expect(doc.conformances == ["Shape", "Equatable", "CustomStringConvertible"])
        #expect(doc.sectionOrder.contains("Relationships") && doc.displayTitle == "Circle")
        let member = QuickHelpDocument(hover: "```swift\nfunc area() -> Double\n```", file: f.path)
        #expect(member.conformances.isEmpty && member.displayTitle == "area()")
    }

    // MARK: P-087

    @Test func sdkDeclarationsAndAlternates() {
        let interface = """
        import Swift
        extension Combine.Publishers {
          public struct Count<Upstream> : Combine.Publisher where Upstream : Combine.Publisher {
            public let upstream: Upstream
            @inlinable public func receive<S>(subscriber: S) { if true { } }
          }
        }
        public protocol Subject {
        }
        """
        let c = OpenQuicklySDK.declarations(inInterface: interface, module: "Combine", path: "/sdk/Combine.swiftinterface")
        let count = c.first { $0.title == "Count" }
        #expect(count?.groupPath == ["Combine", "Publishers"] && count?.isSDK == true && count?.line == 3)
        #expect(c.first { $0.title == "upstream" }?.groupPath == ["Combine", "Publishers", "Count"])
        #expect(c.first { $0.title == "Subject" }?.groupPath == ["Combine"])
        // A file and its same-named symbol share one row.
        let file = FuzzyMatch.Candidate(title: "Showcase.swift", detail: "", path: "/p/Showcase.swift", kind: .file)
        let sym = FuzzyMatch.Candidate(title: "Showcase", detail: "Showcase.swift", path: "/p/Showcase.swift", line: 3, kind: .symbol, symbolKind: .struct)
        let rows = OpenQuicklyResultRow.search("Showcase", project: [file, sym], sdk: c)
        #expect(rows.count == 1 && rows[0].alternatesText == "1 Alternate")
        let sdkRows = OpenQuicklyResultRow.search("Count", project: [file], sdk: c)
        #expect(sdkRows.first?.candidate.title == "Count")
        #expect(FuzzyMatch.prefiltered("cnt", c).map(\.title) == ["Count"])
    }

    // MARK: P-085

    @Test func renameModeScopesAndExcerpts() {
        let a = "/w/Greeter.swift", b = "/w/README.md"
        let src = "// Greeter says hi\nstruct Greeter {\n  let s = \"Greeter\"\n}\nlet g = Greeter()\n"
        let code: [String: [NSRange]] = [a: [NSRange(location: 26, length: 7), NSRange(location: 66, length: 7)]]
        var m = RenameMode(oldName: "Greeter", code: code, files: [a: src, b: "Use Greeter.\n"])
        #expect(m.count(.code) == 2 && m.count(.comments) == 1 && m.count(.strings) == 1 && m.count(.other) == 1 && m.count(.fileNames) == 1)
        // §5: every scope with occurrences starts included, under All.
        #expect(m.isAllIncluded && m.allTitle == "All (6)" && m.title(.comments) == "Comments (1)")
        m.toggle(.comments)
        #expect(m.includedCount == 5 && !m.isAllIncluded)
        m.toggleAll()
        #expect(m.isAllIncluded && m.includedCount == 6)
        // A file's checkbox leaves it out; its triangle folds its excerpts.
        m.toggleFile(b)
        #expect(m.includedCount == 5 && m.textEdits[b] == nil && m.excerpts.first { $0.path == b }?.count == 0)
        m.toggleFile(b)
        m.toggleCollapsed(a)
        #expect(m.excerpts.first { $0.path == a }?.lines.isEmpty == true)
        m.toggleCollapsed(a)
        m.newName = "Welcomer"
        #expect(m.canRename)
        let e = m.excerpts.first { $0.path == a }
        let line2 = e?.lines.first { $0.number == 2 }
        #expect(line2.map { m.preview($0).text } == "struct Welcomer {")
        #expect(m.fileRenames.first?.to == "/w/Welcomer.swift")
        #expect(m.textEdits[b]?.count == 1 && RenameMode.apply(m.textEdits[b] ?? [], to: "Use Greeter.\n") == "Use Welcomer.\n")
        m.newName = "9bad"
        #expect(!m.canRename)
    }

    // MARK: Fix round 1

    /// Bug 8: the list goes above its line when there is no room below,
    /// and stays inside the area either way.
    @Test func completionListStaysInsideTheArea() {
        let area = CGRect(x: 0, y: 0, width: 800, height: 400)
        let size = CGSize(width: 247, height: 230)
        let low = CompletionListLayout.place(lineTop: 360, lineBottom: 378, x: 100, size: size, area: area)
        #expect(low.above && low.frame.maxY <= 358 && low.frame.minY >= 0)
        let high = CompletionListLayout.place(lineTop: 40, lineBottom: 58, x: 700, size: size, area: area)
        #expect(!high.above && high.frame.minY == 60 && high.frame.maxX <= 800)
        // Neither side has room: the larger one, held inside the area.
        let mid = CompletionListLayout.place(lineTop: 180, lineBottom: 198, x: 0, size: CGSize(width: 247, height: 300), area: area)
        #expect(mid.frame.minY >= 0 && mid.frame.maxY <= 400)
    }

    /// Bug 4: a function's prepareRename placeholder is its compound name;
    /// the occurrences are its base name, wherever the server's paths point.
    @Test func renameModeFindsAFunctionsOccurrences() throws {
        #expect(RenameMode.names(placeholder: "greet(times:)", rangeText: "greet") == ("greet", "greet(times:)"))
        #expect(RenameMode.serverName("welcome", compound: "greet(times:)") == "welcome(times:)")
        #expect(RenameMode.serverName("welcome(count:)", compound: "greet(times:)") == "welcome(count:)")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("b6-rename-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent("main.swift")
        let text = "struct G {\n  func greet(times: Int) {}\n}\nG().greet(times: 1)\nG().greet(times: 2)\n"
        try text.write(to: file, atomically: true, encoding: .utf8)
        // The server names the resolved path (/private/var/…); the texts are keyed by the workspace's.
        let resolved = URL(fileURLWithPath: file.resolvingSymlinksInPath().path)
        func pos(_ o: Int) -> Position { LineIndex(text).position(at: o) }
        let ns = text as NSString
        var edits: [TextEdit] = []
        var from = 0
        while case let r = ns.range(of: "greet", range: NSRange(location: from, length: ns.length - from)), r.location != NSNotFound {
            edits.append(TextEdit(start: pos(r.location), end: pos(NSMaxRange(r)), newText: "greet"))
            let t = ns.range(of: "times", range: NSRange(location: NSMaxRange(r), length: ns.length - NSMaxRange(r)))
            edits.append(TextEdit(start: pos(t.location), end: pos(NSMaxRange(t)), newText: "times"))
            from = NSMaxRange(r)
        }
        let code = RenameMode.codeRanges(WorkspaceEdit(changes: [resolved: edits]), texts: [file.path: text], baseName: "greet")
        #expect(code[file.path]?.count == 3)
        let mode = RenameMode(oldName: "greet", code: code, files: [file.path: text])
        #expect(mode.count(.code) == 3 && mode.excerpts.first?.lines.isEmpty == false)
        // No server answer yet: the name's code occurrences in the file.
        #expect(RenameMode.codeWordRanges(of: "greet", in: "// greet\nlet s = \"greet\"\ngreet()\n", fileName: "a.swift").count == 1)
    }

    // MARK: Fix round 2

    /// §12: an exact file or type name ranks first; an Objective-C class's
    /// header opens at its @interface.
    @Test func openQuicklyRanksExactNamesFirst() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("b6-oq-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let header = dir.appendingPathComponent("NSString.h")
        try "#import <Foundation/NSObject.h>\n\n@interface NSString : NSObject\n@end\n".write(to: header, atomically: true, encoding: .utf8)
        let sdk = [FuzzyMatch.Candidate(title: "NSString.h", detail: "", path: header.path, kind: .file, groupPath: ["SDK", "Frameworks", "Foundation"], isSDK: true),
                   FuzzyMatch.Candidate(title: "NSStringEncoding", detail: "", path: "/sdk/F.swiftinterface", line: 1, kind: .symbol, symbolKind: .typealias,
                                        groupPath: ["Foundation"], isSDK: true)]
        let project = [FuzzyMatch.Candidate(title: "NSStringHelpers.swift", detail: "", path: "/p/NSStringHelpers.swift", kind: .file)]
        let rows = OpenQuicklyResultRow.search("NSString", project: project, sdk: sdk)
        #expect(rows.first?.candidate.title == "NSString.h" && rows.first?.candidate.line == 3)
        let counter = [FuzzyMatch.Candidate(title: "CounterView.swift", detail: "", path: "/p/CounterView.swift", kind: .file),
                       FuzzyMatch.Candidate(title: "Counter.swift", detail: "", path: "/p/Counter.swift", kind: .file)]
        #expect(OpenQuicklyResultRow.search("Counter", project: counter, sdk: []).first?.candidate.title == "Counter.swift")
    }

    /// §6: after `Type(` the list is the initializer's parameter lists.
    @Test func typeCallShowsParameterLists() {
        #expect(CompletionListLayout.isTypeCall(lineBeforeCaret: "    let c = Circle("))
        #expect(!CompletionListLayout.isTypeCall(lineBeforeCaret: "    print(") && !CompletionListLayout.isTypeCall(lineBeforeCaret: "x.Circle("))
        var i = CompletionItem(label: "(radius: Double)", insertText: "radius: ${1:Double})")
        i.kind = 4
        let items = [i, CompletionItem(label: "area", insertText: "area", kind: 10), CompletionItem(label: "init(r: Int)", insertText: "r: 1)")]
        #expect(CompletionListLayout.parameterLists(items).map(\.label) == ["(radius: Double)", "(r: Int)"])
    }

    /// §5: the name is typed in place: the active occurrence splits its line.
    @Test func renameModeTypesTheNameInPlace() {
        let a = "/w/main.swift"
        let text = "struct G {}\nlet x = G()\nlet y = G()\n"
        let ns = text as NSString
        let first = ns.range(of: "G()")
        let second = ns.range(of: "G()", range: NSRange(location: NSMaxRange(first), length: ns.length - NSMaxRange(first)))
        var m = RenameMode(oldName: "G", code: [a: [NSRange(location: 7, length: 1), NSRange(location: first.location, length: 1),
                                                     NSRange(location: second.location, length: 1)]], files: [a: text])
        m.symbolPath = a
        m.symbolOffset = first.location
        #expect(m.activeOccurrence?.line == 2)
        m.newName = "Greeter"
        let line2 = m.excerpts.first?.lines.first { $0.number == 2 }
        let split = line2.flatMap { m.activeSplit($0, path: a) }
        #expect(split?.before == "let x = " && split?.after == "()")
        let line3 = m.excerpts.first?.lines.first { $0.number == 3 }
        #expect(line3.flatMap { m.activeSplit($0, path: a) } == nil && line3.map { m.preview($0).text } == "let y = Greeter()")
    }
}
