import Foundation
import Testing
@testable import YcodeIDECore

/// Beta 6's shared editor-text model (B6-TEXT; `parity-inventory.md` P-055,
/// P-056, P-057, P-058, P-060, P-072): what both IDEs draw from.
@Suite struct B6TextCoreTests {
    static let source = """
    struct S {
        func a() {
            print(1)
        } else {
            print(2)
        }
        // MARK: - Helpers
        // MARK: Other
        func b() { }
    }
    """

    // MARK: P-057

    @Test func foldedLineKeepsTheClosingBrace() {
        let regions = FoldRegions.regions(in: Self.source, language: .swift)
        let a = try! #require(regions.first { $0.startLine == 2 })
        // The closing line is hidden too: `{ ••• } else {` on the fold line.
        #expect(a.hiddenLines == 3...4)
        let lines = EditorFolding.foldedLines(regions: regions, folded: [2], text: Self.source, language: .swift)
        let f = try! #require(lines[2])
        #expect(f.headEnd == "    func a() {".utf16.count)
        #expect(f.tail == "} else {" && f.endLine == 4 && f.tailStart == 4)
        // An outer fold hides an inner one's token.
        let both = EditorFolding.foldedLines(regions: regions, folded: [1, 2], text: Self.source, language: .swift)
        #expect(Set(both.keys) == [1])
        #expect(EditorFolding.hiddenLines(regions: regions, folded: [1]) == Set(2...10))
    }

    @Test func tokenGeometryAndCaret() {
        let box = EditorFolding.tokenBox(x: 100, lineHeight: 18)
        #expect(box.width == 27 && box.x == 103 && box.height == 14)
        #expect(EditorFolding.tailX(tokenStart: 100) == 133)
        #expect(EditorFolding.tokenFill(dark: true) == 0x434242)
        let r = FoldRegion(startLine: 2, endLine: 6, depth: 1)
        let f = EditorFolding.FoldedLine(line: 2, headEnd: 14, tail: "}", endLine: 6, tailStart: 4)
        #expect(EditorFolding.caretAfterFold(caretLine: 4, region: r, folded: f) { _ in 20 } == 34)
        #expect(EditorFolding.caretAfterFold(caretLine: 2, region: r, folded: f) { _ in 20 } == nil)
        let hidden: Set<Int> = [3, 4, 5, 6]
        #expect(EditorFolding.skipHidden(target: 3, movingDown: true, hidden: hidden, lineCount: 10) == 7)
        #expect(EditorFolding.skipHidden(target: 6, movingDown: false, hidden: hidden, lineCount: 10) == 2)
    }

    // MARK: P-058

    @Test func foldMotionCurves() {
        #expect(FoldMotion.fold.start == 0.213 && FoldMotion.fold.end == 0.579 && FoldMotion.fold.bezier == .easeIn)
        #expect(FoldMotion.unfold.bezier == .easeOut && abs(FoldMotion.unfold.duration - 0.300) < 1e-9)
        #expect(abs(FoldMotion.foldMethods.duration - 0.484) < 1e-9)
        #expect(abs(FoldMotion.unfoldMethods.duration - 0.508) < 1e-9)
        // Ease-in: under half the way at half the time; ease-out: over.
        let f = FoldMotion.fold
        #expect(f.progress(elapsed: f.delay + f.duration / 2) < 0.5)
        let u = FoldMotion.unfold
        #expect(u.progress(elapsed: u.delay + u.duration / 2) > 0.5)
        // The lines below a 36-point body slide up by its closed share.
        let blocks = [FoldMotion.Block(top: 100, height: 36)]
        #expect(FoldMotion.offset(of: 200, blocks: blocks, progress: 0.5, folding: true) == -18)
        #expect(FoldMotion.offset(of: 50, blocks: blocks, progress: 0.5, folding: true) == 0)
        #expect(FoldMotion.offset(of: 200, blocks: blocks, progress: 0, folding: false) == -36)
        #expect(FoldMotion.flash(.fold, elapsed: f.total + 0.01) > 0 && FoldMotion.flash(.fold, elapsed: f.total + 0.1) == 0)
    }

    /// Fix round 2: from the first moving frame to the last, the measured
    /// totals (fold ≈ 420, unfold ≈ 313, Fold Methods ≈ 528 ms), not
    /// Ycode's first cut (688, 608, 783: a 300-ms flash after the motion).
    @Test func foldTimelineTotalsMatchTheMeasurement() {
        for (k, measured) in [(FoldMotion.Kind.fold, 0.420), (.unfold, 0.313), (.foldMethods, 0.528)] {
            #expect(abs(FoldMotion.total(k) - measured) < 0.001, "\(k)")
            // The timeline: still until the delay, moving, flashing, done.
            let c = FoldMotion.curve(k)
            let first = stride(from: 0.0, to: 2, by: Motion.frame).first { c.progress(elapsed: $0) > 0 } ?? -1
            let last = Array(stride(from: 0.0, to: 2, by: Motion.frame)).last { c.progress(elapsed: $0) < 1 || FoldMotion.flash(k, elapsed: $0) > 0 } ?? -1
            #expect(abs(first - c.delay) <= Motion.frame, "\(k) first \(first)")
            #expect(abs((last - first) - measured) <= 2 * Motion.frame, "\(k) \(last - first)")
        }
        #expect(FoldMotion.flashDuration(.unfoldMethods) > 0 && FoldMotion.total(.unfoldMethods) < 0.6)
    }

    // MARK: P-060

    @Test func ribbonHoverRegion() {
        let regions = FoldRegions.regions(in: Self.source, language: .swift)
        #expect(EditorFolding.hoverRegion(regions, line: 3)?.startLine == 2)
        #expect(EditorFolding.hoverRegion(regions, line: 8)?.startLine == 1)
        #expect(EditorFolding.ribbonLevel(depth: 0, dark: true) == 0x3A3A3A && EditorFolding.ribbonLevel(depth: 1, dark: true) == 0x4C4C4C)
        #expect(EditorFolding.ribbonHover(dark: true) == (0x222222, 0x6F6F6F, 0x9F9F9F) && EditorFolding.ribbonHoverWidth == 11)
        #expect(EditorAnnotationLook.band(error: false, dark: false) == 0xEFDA9F && EditorAnnotationLook.tint(error: false, dark: false) == 0xFCF4DE)
        #expect(EditorAnnotationLook.band(error: true, dark: false) == 0xF8D2CC && EditorAnnotationLook.changeBar(staged: false, dark: false).fill == 0xABCFFD)
        #expect(EditorAnnotationLook.minimapMark(error: false, dark: false) == 0xDECB94 && EditorAnnotationLook.minimapMark(error: true, dark: false) == 0xE6C3BE)
    }

    // MARK: P-056

    @Test func minimapLandmarksAndMapping() {
        #expect(MinimapLandmarks.markTitle("    // MARK: - Helpers") == "Helpers")
        #expect(MinimapLandmarks.markTitle("// MARK: Other") == "Other")
        #expect(MinimapLandmarks.markTitle("// MARK: -") == "")
        #expect(MinimapLandmarks.markTitle("// not a mark") == nil)
        let l = MinimapLandmarks.landmarks(in: Self.source, language: .swift)
        #expect(l.map(\.title) == ["S", "a", "Helpers", "Other", "b"])
        #expect(l.filter(\.isMark).map(\.line) == [7, 8])
        #expect(MinimapLandmarks.tile(.symbol(.struct))?.letter == "S" && MinimapLandmarks.tile(.mark) == nil)
        #expect(MinimapLandmarks.landmark(atRow: 6, in: l, rowOfLine: { $0 - 1 })?.title == "Helpers")
        #expect(MinimapLandmarks.landmark(atRow: 30, in: l, rowOfLine: { $0 - 1 }) == nil)
        // The box follows the pointer: 60 points of travel is 360 of text.
        #expect(MinimapLandmarks.dragTop(startTop: 100, startPointer: 50, pointer: 110, scale: 1.0 / 6) == 460)
        #expect(MinimapLandmarks.hoverDelay == 0.171 && MinimapLandmarks.clickScroll.duration == 0.210)
        // A wrapped line takes more than one row.
        let rows = MinimapLandmarks.lineRows("a\n" + String(repeating: "x ", count: 60) + "\nb", columns: 40, tabWidth: 4, wraps: true)
        #expect(rows[0] == 0 && rows[1] == 1 && rows[2] > 2)
    }

    // MARK: Bug 5

    @Test func issueLinesFollowEditsAndReloads() {
        var t = IssueLineTracker<String>()
        t.receive([("w", 3), ("e", 9)])
        t.edited(startLine: 1, removedLines: 0, addedLines: 2)
        #expect(t.shown == [5: ["w"], 11: ["e"]])
        // The same issues in another pass keep their places; a new one
        // shows on its own line.
        t.receive([("e", 9), ("w", 3), ("live", 4)])
        #expect(t.shown == [5: ["w"], 11: ["e"], 4: ["live"]])
        t.edited(startLine: 4, removedLines: 1, addedLines: 0)   // line 5 removed
        #expect(t.shown == [4: ["live"], 10: ["e"]])
        // A reload drops them; a different pass (the live issue gone) keeps
        // the build's old ones off the new text.
        t.reloaded()
        #expect(t.shown.isEmpty)
        t.receive([("w", 3), ("e", 9)])
        #expect(t.shown.isEmpty)
        t.receive([("w", 3), ("e", 9), ("new", 1)])
        #expect(t.shown == [1: ["new"]])
        // A build start forgets: its issues describe the text as it is.
        t.forget()
        t.receive([("e", 9)])
        #expect(t.shown == [9: ["e"]])
        #expect(IssueLineTracker<String>.lineBreaks("a\nb\n") == 2)
    }

    // MARK: P-055, P-072

    @Test func annotationLook() {
        #expect(MinimapLandmarks.isMarkLine("// MARK: - Models"))
        #expect(EditorAnnotationLook.markRuleStart == EditorAnnotationLook.tintStart)
        #expect(EditorAnnotationLook.tint(error: false, dark: true) == 0x3A3523 && EditorAnnotationLook.tint(error: true, dark: true) == 0x4E2825)
        #expect(EditorAnnotationLook.tile(error: false, dark: true) == 0x5B543A && EditorAnnotationLook.tile(error: true, dark: true) == 0x723A35)
        #expect(EditorAnnotationLook.changeBar(staged: false, dark: true) == (0x0091FF, 0x1B558A))
        #expect(EditorAnnotationLook.changeBarX == 3 && EditorAnnotationLook.changeBarWidth == 4)
    }
}
