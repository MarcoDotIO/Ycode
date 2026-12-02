import Foundation
import SwiftUI
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell
#if os(Linux)
import OVPlatform
#endif

/// Code folding in the Linux editor (beta 6, B6-TEXT; `parity-inventory.md`
/// P-057, P-058, P-060; `specs/ide/source-editor.md` §Code folding), as the
/// macOS editor folds:
///
/// - the regions (`FoldRegions`: braces, and comment blocks);
/// - Fold / Unfold (Ctrl+Alt+← / →, ⌥⌘ on macOS), Unfold All, Fold / Unfold
///   Methods & Functions (Ctrl+Alt+Shift+← / →), Fold / Unfold Comment
///   Blocks (the menu), through `EditorFoldingTarget`;
/// - the ribbon (Settings ▸ Editing ▸ Code folding ribbon, off by default):
///   a 6-point strip in each nesting level's grey, a click folds or
///   unfolds, the hovered block a capsule (`editor-depth-observed.md` §2);
/// - the folded line `{ ••• }` (+the painter), the caret kept on it and
///   moved over folded lines;
/// - the motion: the bodies squash into their fold lines while the lines
///   below slide up (`FoldMotion`), then the braces flash.
@MainActor
final class EditorFoldState {
    /// Folded regions by first line (1-based).
    var folded: Set<Int> = []
    /// The regions and what they were found for.
    private(set) var regions: [FoldRegion] = []
    private(set) var comments: [FoldRegion] = []
    private var regionsRevision = -1
    /// Hidden lines (1-based) of the layout, and a counter the wrap rows
    /// check (+Wrap.swift).
    private(set) var hidden: Set<Int> = []
    private(set) var revision = 0
    /// The folded lines as drawn, by first line.
    private(set) var foldedLines: [Int: EditorFolding.FoldedLine] = [:]
    /// The ribbon's hovered region.
    var hover: FoldRegion?
    /// The caret's line after the last activity (a vertical move's direction).
    var lastCaretLine = 0
    /// The motion in flight.
    var motion: InFlight?
    let timerToken = NSObject()

    struct InFlight {
        var kind: FoldMotion.Kind
        var folding: Bool
        var start: TimeInterval
        /// The moving regions' first lines; their lines stay in the layout
        /// (open) until a fold's motion ends.
        var moving: Set<Int>
        /// The flash's start (nil: still moving); its braces.
        var flashStart: TimeInterval?
        var flashOffsets: [Int] = []
        var flashTails: [Int] = []
    }

    private static var states: [ObjectIdentifier: EditorFoldState] = [:]

    /// The controller's state (kept as long as the controller).
    static func of(_ c: SourceEditorController) -> EditorFoldState {
        let key = ObjectIdentifier(c)
        if let s = states[key] { return s }
        let s = EditorFoldState()
        states[key] = s
        return s
    }

    var allRegions: [FoldRegion] { regions + comments }

    /// Finds the regions again when the text changed; keeps the folds whose
    /// first line still starts one.
    func refresh(_ c: SourceEditorController) {
        let rev = c.buffer.textRevision
        guard rev != regionsRevision else { return }
        regionsRevision = rev
        let text = c.buffer.text
        let language = SourceTokenizer.Language(fileName: (c.document.path as NSString).lastPathComponent)
        regions = FoldRegions.regions(in: text, language: language)
        comments = FoldRegions.commentRegions(in: text, language: language)
        let starts = Set(allRegions.map(\.startLine))
        folded = folded.filter { starts.contains($0) }
        relayout(c)
    }

    /// The layout's hidden lines and the drawn folded lines.
    func relayout(_ c: SourceEditorController) {
        let all = allRegions
        var layoutFolded = folded
        if let m = motion, m.flashStart == nil, m.folding { layoutFolded.subtract(m.moving) }
        let h = EditorFolding.hiddenLines(regions: all, folded: layoutFolded)
        let language = SourceTokenizer.Language(fileName: (c.document.path as NSString).lastPathComponent)
        foldedLines = EditorFolding.foldedLines(regions: all, folded: layoutFolded, text: c.buffer.text, language: language)
        if h != hidden {
            hidden = h
            revision &+= 1
        }
    }
}

extension SourceEditorController: EditorFoldingTarget {
    var folds: EditorFoldState { EditorFoldState.of(self) }

    /// Whether a 0-based line is hidden by a fold.
    func isFolded(_ n: Int) -> Bool { folds.hidden.contains(n + 1) }

    // MARK: Commands

    func performFolding(_ selector: String) -> Bool {
        let f = folds
        f.refresh(self)
        let line = buffer.caretLine + 1
        var next = f.folded
        switch selector {
        case "fold:":
            // A comment block around the caret first, else the innermost brace region.
            let open = { (r: FoldRegion) in r.contains(line: line) && !next.contains(r.startLine) }
            guard let r = f.comments.first(where: open) ?? f.regions.filter(open).max(by: { $0.depth < $1.depth }) else { return true }
            next.insert(r.startLine)
        case "unfold:":
            next = next.filter { s in !(f.allRegions.first { $0.startLine == s }?.contains(line: line) ?? false) }
        case "unfoldAll:": next = []
        case "foldMethodsAndFunctions:", "unfoldMethodsAndFunctions:":
            let language = SourceTokenizer.Language(fileName: (document.path as NSString).lastPathComponent)
            let starts = Set(FoldRegions.functionRegions(in: buffer.text, language: language).map(\.startLine))
            if selector.hasPrefix("fold") { next.formUnion(starts) } else { next.subtract(starts) }
        case "foldCommentBlocks:": next.formUnion(f.comments.map(\.startLine))
        case "unfoldCommentBlocks:": next.subtract(f.comments.map(\.startLine))
        default: return false
        }
        setFolds(next)
        return true
    }

    /// The ribbon's click, or a fold by line (tests): the region starting
    /// at `line` (else the innermost containing it) folds or unfolds.
    func toggleFold(at line: Int) {
        let f = folds
        f.refresh(self)
        guard let r = f.allRegions.first(where: { $0.startLine == line }) ?? FoldRegions.innermost(f.regions, containing: line) else { return }
        var next = f.folded
        if next.contains(r.startLine) { next.remove(r.startLine) } else { next.insert(r.startLine) }
        setFolds(next)
    }

    /// New folds: the layout, the caret on the fold line, the motion.
    func setFolds(_ next: Set<Int>) {
        let f = folds
        guard next != f.folded else { return }
        finishFoldMotion()
        let added = next.subtracting(f.folded), removed = f.folded.subtracting(next)
        f.folded = next
        let folding = !added.isEmpty
        let changed = folding ? added : removed
        if foldMotionEnabled {
            let kind: FoldMotion.Kind = changed.count > 1 ? (folding ? .foldMethods : .unfoldMethods) : (folding ? .fold : .unfold)
            f.motion = .init(kind: kind, folding: folding, start: now, moving: changed)
            scheduleFoldFrame()
        }
        f.relayout(self)
        // P-057: a caret in the folded lines goes to the fold line.
        let all = EditorFolding.hiddenLines(regions: f.allRegions, folded: f.folded)
        let caretLine = buffer.caretLine + 1
        if all.contains(caretLine), let r = f.allRegions.filter({ f.folded.contains($0.startLine) && $0.hiddenLines.contains(caretLine) })
            .min(by: { $0.startLine < $1.startLine }) {
            let language = SourceTokenizer.Language(fileName: (document.path as NSString).lastPathComponent)
            if let fl = EditorFolding.foldedLines(regions: [r], folded: [r.startLine], text: buffer.text, language: language)[r.startLine] {
                buffer.setCaret(buffer.document.lineStart(r.startLine - 1) + fl.headEnd)
            }
        }
        f.lastCaretLine = buffer.caretLine + 1
        // The braces to flash afterwards.
        if f.motion != nil {
            let language = SourceTokenizer.Language(fileName: (document.path as NSString).lastPathComponent)
            for s in changed {
                guard let r = f.allRegions.first(where: { $0.startLine == s }),
                      let fl = EditorFolding.foldedLines(regions: [r], folded: [s], text: buffer.text, language: language)[s] else { continue }
                if fl.headEnd > 0 { f.motion?.flashOffsets.append(buffer.document.lineStart(s - 1) + fl.headEnd - 1) }
                if folding { f.motion?.flashTails.append(s) } else if !fl.tail.isEmpty {
                    f.motion?.flashOffsets.append(buffer.document.lineStart(fl.endLine - 1) + fl.tailStart)
                }
            }
        }
        wrapRows()
        scroll(x: left, y: top)
        invalidate()
    }

    // MARK: Keys and the caret

    /// Ctrl+Alt+← / → (⌥⌘ on macOS): Fold / Unfold; with Shift, Methods &
    /// Functions. True when the key was one.
    func handleFoldKey(left: Bool, right: Bool, control: Bool, alt: Bool, shift: Bool) -> Bool {
        guard left || right, control, alt else { return false }
        let selector = shift ? (left ? "foldMethodsAndFunctions:" : "unfoldMethodsAndFunctions:") : (left ? "fold:" : "unfold:")
        return performFolding(selector)
    }

    #if os(Linux)
    func handleFoldKey(_ e: KeyEvent) -> Bool {
        handleFoldKey(left: e.key == .leftArrow, right: e.key == .rightArrow,
                      control: e.modifiers.contains(.control) || e.modifiers.contains(.command),
                      alt: e.modifiers.contains(.option), shift: e.modifiers.contains(.shift))
    }
    #endif

    /// After any activity: a caret that landed on a folded line moves over
    /// the fold (down: to the line after it; up: to the fold line); one put
    /// there from elsewhere (a find, a jump) opens the folds around it.
    func foldsCaretMoved() {
        let f = folds
        guard !f.folded.isEmpty else { f.lastCaretLine = buffer.caretLine + 1; return }
        f.refresh(self)
        let line = buffer.caretLine + 1
        defer { f.lastCaretLine = buffer.caretLine + 1 }
        let all = EditorFolding.hiddenLines(regions: f.allRegions, folded: f.folded)
        guard all.contains(line) else { return }
        let previous = f.lastCaretLine
        let fold = f.allRegions.filter { f.folded.contains($0.startLine) && $0.hiddenLines.contains(line) }.min { $0.startLine < $1.startLine }
        if let fold, previous == fold.startLine || previous == fold.endLine + 1 {
            let down = previous == fold.startLine
            let target = EditorFolding.skipHidden(target: line, movingDown: down, hidden: all, lineCount: buffer.lineCount)
            let col = buffer.caret - buffer.document.lineStart(line - 1)
            let r = buffer.document.lineRange(target - 1)
            buffer.setCaret(min(r.lowerBound + max(0, col), r.upperBound))
        } else {
            setFolds(f.folded.filter { s in !(f.allRegions.first { $0.startLine == s }?.contains(line: line) ?? false) })
        }
    }

    // MARK: The ribbon

    /// A press at a viewport point: in the ribbon's column with the ribbon
    /// shown, on a region's line, it folds or unfolds; true when it did.
    func ribbonPress(_ p: CGPoint) -> Bool {
        guard Preferences.shared.showFoldingRibbon, isInRibbonColumn(p.x), let line = lineNumber(at: p) else { return false }
        folds.refresh(self)
        guard folds.allRegions.contains(where: { $0.contains(line: line) }) else { return false }
        toggleFold(at: line)
        return true
    }

    /// The pointer over the editor: the ribbon's hovered region.
    func ribbonHover(at p: CGPoint?) {
        let f = folds
        var region: FoldRegion?
        if let p, Preferences.shared.showFoldingRibbon, isInRibbonColumn(p.x), let line = lineNumber(at: p) {
            f.refresh(self)
            region = EditorFolding.hoverRegion(f.allRegions, line: line)
        }
        guard region != f.hover else { return }
        f.hover = region
        invalidate()
    }

    // MARK: The motion

    /// Tests: force the fold motion on or off; nil follows the setting.
    static var foldMotionOverride: Bool?

    var foldMotionEnabled: Bool {
        if let o = Self.foldMotionOverride { return o }
        return !ShellMotion.reducesMotion
    }

    private func scheduleFoldFrame() {
        #if os(Linux)
        connection?.setTimer(folds.timerToken, after: Motion.frame) { [weak self] in self?.foldFrame() }
        #else
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.frame) { [weak self] in self?.foldFrame() }
        #endif
    }

    /// One frame of the motion: draws again, ends it when its time is up.
    func foldFrame(elapsed: TimeInterval? = nil) {
        let f = folds
        guard var m = f.motion else { return }
        let t = elapsed ?? (now - m.start)
        let c = FoldMotion.curve(m.kind)
        if m.flashStart == nil, t >= c.total {
            m.flashStart = m.start + c.total
            f.motion = m
            f.relayout(self)   // a fold's lines leave the layout now
            wrapRows()
            scroll(x: left, y: top)
        } else if m.flashStart != nil, t >= c.total + FoldMotion.flashDuration(m.kind) {
            f.motion = nil
            invalidate()
            return
        }
        invalidate()
        if elapsed == nil { scheduleFoldFrame() }
    }

    func finishFoldMotion() {
        let f = folds
        guard f.motion != nil else { return }
        f.motion = nil
        f.relayout(self)
        wrapRows()
    }

    /// The motion's progress now (nil: none, or flashing).
    var foldProgress: (folding: Bool, progress: Double, moving: Set<Int>)? {
        guard let m = folds.motion, m.flashStart == nil else { return nil }
        return (m.folding, FoldMotion.curve(m.kind).progress(elapsed: now - m.start), m.moving)
    }

    /// How strongly the braces flash now (0: not).
    var foldFlash: Double {
        guard let m = folds.motion, let s = m.flashStart else { return 0 }
        return max(0, 1 - (now - s) / FoldMotion.flashDuration(m.kind))
    }
}

/// Reduce Motion for the editor's own motion: OpenViews' setting
/// (`OV_REDUCE_MOTION=1`).
enum ShellMotion {
    static var reducesMotion: Bool { ["1", "true", "yes"].contains(ProcessInfo.processInfo.environment["OV_REDUCE_MOTION"]?.lowercased() ?? "") }
}
