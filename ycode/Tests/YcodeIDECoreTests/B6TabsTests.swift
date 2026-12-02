import Foundation
import Testing
@testable import YcodeIDECore

/// B6-TABS's shared model (`docs/beta6/b6-tabs.md`): the tab bar's
/// geometry and motion (P-063, P-032), the jump bar's segment menus (P-074),
/// symbol names with argument labels and kind tiles (P-075), Related Items
/// (P-076) and the edited title (P-069).
@Suite struct B6TabsTests {
    // MARK: P-075

    @Test func swiftFunctionsAreNamedWithTheirArgumentLabels() {
        let text = """
        struct Shapes {
            var area: Double
            init(x: Int, y: Int) {}
            init?(name: String) {}
            func insert(_ s: Int) {}
            func totalArea(of shapes: [Int]) -> Double { 0 }
            func scaled<T: Equatable>(by k: T, _ f: (Int) -> Bool = { $0 > 1 }) {}
            func reset() {}
        }
        func main() {}
        """
        let s = SymbolScanner.symbols(in: text, language: .swift)
        let members = s[0].children.map(\.displayName)
        #expect(members == ["area", "init(x:y:)", "init(name:)", "insert(_:)", "totalArea(of:)", "scaled(by:_:)", "reset()"])
        #expect(s.last?.displayName == "main()")
        // The tiles: M for methods and initializers, P for properties, F for functions.
        #expect(SymbolTile(kind: .function, isMember: true).letter == "M")
        #expect(SymbolTile(kind: .property, isMember: true).letter == "P")
        #expect(SymbolTile(kind: .function, isMember: false).letter == "f")
        #expect(SymbolTile(kind: .initializer, isMember: true).letter == "I")
        #expect(SymbolTile(kind: .enumCase, isMember: true).letter == "K" && SymbolTile(kind: .enum, isMember: false).color == 0xFFA914)
    }

    // MARK: P-074

    @Test func segmentMenusListContentsAndSiblingsWithTheCurrentChecked() {
        let a = NavigatorNode(name: "A.swift", kind: .file, path: "/w/Sources/A.swift")
        let b = NavigatorNode(name: "B.swift", kind: .file, path: "/w/Sources/B.swift")
        let sources = NavigatorNode(name: "Sources", kind: .folder, path: "/w/Sources", children: [a, b])
        let products = NavigatorNode(name: "Products", kind: .group, path: nil, children: [])
        let root = NavigatorNode(name: "W", kind: .container, path: "/w", children: [sources, products])
        #expect(JumpBarSegmentMenus.trail(to: "/w/Sources/B.swift", in: root).map(\.name) == ["W", "Sources", "B.swift"])
        // The project: its contents, groups as sub-menus.
        let project = JumpBarSegmentMenus.menu(segment: 0, path: "/w/Sources/B.swift", root: root)
        #expect(project.map(\.title) == ["Sources", "Products"] && project.map(\.kind) == [.submenu, .submenu])
        #expect(project[0].isChecked && project[0].children.map(\.title) == ["A.swift", "B.swift"])
        #expect(project[1].children == [.noItems])
        // A group: its siblings; the file: its siblings, the current checked.
        #expect(JumpBarSegmentMenus.menu(segment: 1, path: "/w/Sources/B.swift", root: root).map(\.title) == ["Sources", "Products"])
        let file = JumpBarSegmentMenus.menu(segment: 2, path: "/w/Sources/B.swift", root: root)
        #expect(file.map(\.title) == ["A.swift", "B.swift"] && file.map(\.isChecked) == [false, true])
        #expect(file[0].action == .open(path: "/w/Sources/A.swift", line: nil))
    }

    @Test func symbolMenuHasMarkSectionsTilesAndIndent() {
        let text = """
        // MARK: - Model
        struct Model {
            func load() {}
        }
        // MARK: Helpers
        func help(_ x: Int) {}
        """
        let symbols = SymbolScanner.symbols(in: text, language: .swift)
        let marks = SourceMark.marks(in: text)
        #expect(marks == [SourceMark(line: 1, title: "Model", separator: true), SourceMark(line: 5, title: "Helpers", separator: false)])
        let rows = JumpBarSegmentMenus.symbolMenu(symbols, marks: marks, current: symbols[0].children[0])
        // §7: MARK titles bold with the flag, a separator between sections, items indented under them.
        #expect(rows.map(\.kind) == [.item, .item, .item, .separator, .item, .item])
        #expect(rows.map(\.title) == ["Model", "Model", "load()", "", "Helpers", "help(_:)"])
        #expect(rows[0].isBold && rows[0].glyphName == SourceMark.flagGlyph && rows[0].action == .line(1) && rows[4].isBold)
        #expect(rows[2].indent == 2 && rows[2].tile?.letter == "M" && rows[2].isChecked && rows[2].action == .line(3))
        #expect(rows[1].indent == 1 && rows[1].tile?.letter == "S" && rows[5].tile?.letter == "f")
        // To-do comments are rows.
        let todo = SourceMark.marks(in: "func a() {}\n// TODO: tidy\n")
        #expect(todo == [SourceMark(line: 2, title: "TODO: tidy", separator: false, isTodo: true)])
        #expect(SourceMark.marks(in: "#pragma mark - Views\n").first == SourceMark(line: 1, title: "Views", separator: true))
    }

    /// Fix round 3: narrowed rows keep their parents' names; to-do rows
    /// have their glyph.
    @Test func filteredRowsNameTheirParents() {
        let text = """
        // MARK: - Books
        struct Ledger {
            func lookup(_ k: Int) {}
        }
        struct Cache {
            enum Slot { case a }
            func lookup(_ k: Int) {}
        }
        // TODO: lookup speed
        func lookup(all: Bool) {}
        """
        let rows = JumpBarSegmentMenus.symbolMenu(SymbolScanner.symbols(in: text, language: .swift), marks: SourceMark.marks(in: text), current: nil)
        #expect(rows.first { $0.title.hasPrefix("TODO") }?.glyphName == SourceMark.todoGlyph)
        let narrowed = JumpBarSegmentMenus.filtered(rows, query: "look")
        #expect(narrowed.map(\.title) == ["Ledger \u{203A} lookup(_:)", "Cache \u{203A} lookup(_:)", "TODO: lookup speed", "lookup(all:)"])
        #expect(narrowed.filter { $0.title.contains("(") }.allSatisfy { $0.tile != nil && $0.indent == 0 })
        #expect(JumpBarSegmentMenus.filtered(rows, query: "slot").map(\.title) == ["Cache \u{203A} Slot"])
    }

    // MARK: P-076

    @Test func relatedItemsRows() {
        let rows = RelatedItemsMenu.items(recent: ["/w/B.swift", "/w/A.swift", "/w/B.swift"], modified: ["/w/A.swift"], counterparts: [],
                                          current: "/w/A.swift", limit: 10)
        // §1, a Swift file with no counterpart.
        #expect(rows.map(\.title) == ["Recent Files", "Locally Modified Files", "", "Counterparts", "", "Preprocess", "Assembly", "", "Documentation Preview", "Disassembly", "", "Generated Interface"])
        #expect(rows[0].kind == .submenu && rows[1].kind == .submenu && rows[11].kind == .submenu)
        let recent = rows[0].children
        #expect(recent.map(\.title) == ["B.swift", "A.swift", "", "Clear Menu", "Number of Recent Files"])
        #expect(recent[1].isChecked && recent[3].action == .clearRecentFiles)
        #expect(recent[4].children.first { $0.isChecked }?.title == "10")
        #expect(rows[1].children.map(\.title) == ["A.swift"])
        #expect(!rows[3].isEnabled && !rows[5].isEnabled && !rows[9].isEnabled)
        // A file with a counterpart: "Counterparts (1) ›", no Documentation Preview.
        let with = RelatedItemsMenu.items(recent: [], modified: [], counterparts: ["/w/ATests.swift"], current: "/w/A.swift")
        #expect(with[3].kind == .submenu && with[3].title == "Counterparts (1)" && with[3].children.map(\.title) == ["ATests.swift"])
        #expect(!with.map(\.title).contains("Documentation Preview"))
        #expect(with[0].children.first == .noItems && with[1].children == [.noItems])
    }

    // MARK: P-063, P-032

    @Test func tabGeometryAndMotion() {
        typealias S = EditorTabBarStyle
        #expect(S.tabHeight == 24 && S.trackInset == 8.5)
        let a = S.tabFrame(0, count: 2, trackWidth: 400), b = S.tabFrame(1, count: 2, trackWidth: 400)
        #expect(a.width == b.width && a.x == 2 && abs(b.x + b.width - 398) < 0.001)
        // §3: four tabs in an 834-pt track are 207.5 wide.
        #expect(abs(S.tabFrame(0, count: 4, trackWidth: 834).width - 207.5) < 0.001)
        #expect(S.barHeight == 32 && S.trackHeight == 28 && S.closeCentreInset == 12)
        #expect(S.tab(at: 10, count: 2, trackWidth: 400) == 0 && S.tab(at: 300, count: 2, trackWidth: 400) == 1)
        #expect(S.tabFill(dark: true, selected: true) == 0x5D5D5D && S.trackColor(dark: true) == 0x404040 && S.trackColor(dark: false) == 0xE7E8E8 && S.tabFill(dark: true, selected: false) == nil)
        // The close: whole until +70 ms, ease-out to nothing at +320 ms.
        #expect(EditorTabMotion.closingWidth(100, at: 0.05) == 100)
        let mid = EditorTabMotion.closingWidth(100, at: 0.195)
        #expect(mid > 0 && mid < 50)   // ease-out: more than half gone at half time
        #expect(EditorTabMotion.closingWidth(100, at: 0.33) == 0 && EditorTabMotion.closingWidth(100, at: 0, reduceMotion: true) == 0)
        // The selection: 5 frames.
        #expect(abs(EditorTabMotion.selectionMove.end - 5.0 / 120) < 0.0001)
        #expect(EditorTabMotion.selectionX(from: 0, to: 100, at: 0.05) == 100)
        #expect(EditorTabHoverControls.shows(selected: true, hovered: false) && !EditorTabHoverControls.shows(selected: false, hovered: false))
        // Titles: a file's name, "Start Page", "New Tab".
        #expect(EditorTabDescriptor(content: .file("/w/Shapes.swift")).title == "Shapes.swift")
        #expect(EditorTabDescriptor(content: .startPage).title == "Start Page" && EditorTabDescriptor(content: .empty).title == "New Tab")
        let tip = EditorTabToolTip.of(path: "/w/Parity/Shapes.swift", components: [("Parity", "p"), ("Parity", "f"), ("Shapes.swift", "d")])
        #expect(tip.name == "Shapes.swift" && tip.pathLine == "Parity \u{203A} Parity")
        #expect(StartPageMetrics.fieldWidth(forEditorWidth: 1200) == 702 && StartPageMetrics.fieldWidth(forEditorWidth: 500) == 452)
    }

    // MARK: P-069

    @Test func editedTitle() {
        #expect(EditedState.windowTitle("Parity \u{2014} Shapes.swift", edited: true) == "Parity \u{2014} Shapes.swift \u{2014} Edited")
        #expect(EditedState.windowTitle("Parity \u{2014} Shapes.swift", edited: false) == "Parity \u{2014} Shapes.swift")
    }
}
