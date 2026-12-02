import Foundation
import SwiftUI
import YcodeBuild
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell
#if os(Linux)
import OVPlatform
#endif

// YCODE_IDE_B6TEXT=<prefix>: the B6-TEXT items (1.0.0-beta.6,
// `parity-inventory.md`) on the Linux IDE. Open a workspace with a Swift
// file that has `// MARK: -` lines and functions (the first such file).
//
//   p055-mark-dark, -light   MARK lines bold, the rule from the number column
//   p055-json                a JSON file's keys (when the workspace has one)
//   p056-chip                the minimap's chip over a landmark (`b6text chip …`)
//   p056-click-mid, -end     a click 60 % down: mid-scroll and settled
//   p056-drag                the box dragged 20 points (`b6text drag …`)
//   p057-folded, -light      Ctrl+Alt+← in a function: `{ ••• }`, caret on it
//   p058-fold-mid            the fold's motion half-way
//   p060-ribbon, -hover      the ribbon shown, a region hovered
//   p060-methods             Fold Methods & Functions (Ctrl+Alt+Shift+←)
//   p072-issues, -light      a warning and an error, a change bar, instances
//
// Each state writes <prefix>-<state>.png and prints one line.
/// What the walk shows without a build or a repository: issues and change
/// bars for the open file (nil: the model's own).
@MainActor
enum B6TextWalkOverrides {
    static var issues: [Int: EditorLineIssue]?
    static var changes: [SourceChangeRegion]?
}

extension ShellDriver {
    #if os(Linux)
    static func b6TextWalk(_ app: ShellAppModel, prefix: String) async {
        guard let w = app.workspace else { say("b6text: no workspace"); return }
        func shot(_ state: String, settle: Double = 0.6) async {
            await pause(settle)
            say("b6text \(state): " + OpenViewsAutomation.screenshot(0, to: "\(prefix)-\(state).png"))
        }
        let files = w.root.allFiles.compactMap(\.path).filter { $0.hasSuffix(".swift") && !$0.hasSuffix("Package.swift") }
        let withMarks = files.first { (try? String(contentsOfFile: $0, encoding: .utf8))?.contains("// MARK: -") == true }
        guard let path = withMarks ?? files.first else { say("b6text: no Swift file"); return }
        if let ids = w.root.idPath(to: path) { for id in ids.dropLast() { w.setExpanded(id, true) } }
        w.open(path)
        let prefs = Preferences.shared
        let saved = (prefs.appearance, prefs.showFoldingRibbon)
        defer { (prefs.appearance, prefs.showFoldingRibbon) = saved }
        prefs.appearance = .dark
        await pause(1.0)
        guard let doc = w.editor else { say("b6text: no editor"); return }
        let c = SourceEditorController.of(doc)
        let text = doc.buffer.text

        // P-055.
        say("b6text marks \(EditorMarkLines.lines(c).sorted())")
        await shot("p055-mark-dark")
        prefs.appearance = .light
        await shot("p055-mark-light")
        prefs.appearance = .dark

        // P-056: hover a landmark, click, drag.
        let state = MinimapLandmarkState.of(c)
        let marks = state.landmarks(c)
        say("b6text landmarks \(marks.count) \(marks.prefix(6).map(\.title))")
        if let l = marks.first(where: { !$0.isMark }) ?? marks.first, let m = frame("minimap") {
            let y = state.y(c, line: l.line) + 1
            OpenViewsAutomation.move(to: CGPoint(x: m.midX, y: m.minY + y))
            await pause(0.4)
            say("b6text chip hovered=\(state.hovered?.title ?? "-") shown=\(state.chipShown)")
            await shot("p056-chip", settle: 0.2)
            let before = c.top
            await OpenViewsAutomation.click(at: CGPoint(x: m.midX, y: m.minY + m.height * 0.6))
            await pause(0.1)
            await shot("p056-click-mid", settle: 0)
            await pause(0.4)
            say("b6text click top \(before) -> \(c.top)")
            await shot("p056-click-end", settle: 0.1)
            let box = state.box(c)
            let start = c.top
            let from = CGPoint(x: m.midX, y: m.minY + (box.lowerBound + box.upperBound) / 2)
            OpenViewsAutomation.pointer(.down, at: from)
            await pause(0.1)
            for k in 1...4 {
                OpenViewsAutomation.pointer(.moved, at: CGPoint(x: from.x, y: from.y + CGFloat(k) * 5))
                await pause(0.05)
            }
            OpenViewsAutomation.pointer(.up, at: CGPoint(x: from.x, y: from.y + 20))
            await pause(0.3)
            say("b6text drag top \(start) -> \(c.top) (expected +\(20 / CGFloat(EditorMetrics.minimapScale)))")
            await shot("p056-drag", settle: 0.1)
            c.scroll(x: 0, y: 0)
        }

        // P-057, P-058: fold the first function from inside it.
        let lines = text.components(separatedBy: "\n")
        if let f = lines.firstIndex(where: { $0.contains("func ") && $0.hasSuffix("{") }) {
            doc.buffer.setCaret(doc.buffer.document.lineStart(f + 1) + 4)
            c.noteActivity()
            await pause(0.3)
            OpenViewsAutomation.press(.leftArrow, modifiers: [.option, .control])
            await pause(0.33)
            await shot("p058-fold-mid", settle: 0)
            await pause(0.8)
            say("b6text folded \(c.folds.folded.sorted()) hidden \(c.folds.hidden.sorted()) caret line \(doc.buffer.caretLine + 1)"
                + " tail \(c.folds.foldedLines.values.first.map(\.tail) ?? "-")")
            await shot("p057-folded")
            prefs.appearance = .light
            await shot("p057-folded-light")
            prefs.appearance = .dark
            // P-060: the ribbon, a hover on it, then Fold Methods.
            prefs.showFoldingRibbon = true
            await shot("p060-ribbon")
            if let e = frame("source") {
                OpenViewsAutomation.move(to: CGPoint(x: e.minX + c.gutterWidth - 6, y: e.minY + c.lineTop(f) - c.top + c.lineHeight / 2))
                await pause(0.3)
                say("b6text ribbon hover \(c.folds.hover.map { "\($0.startLine)...\($0.endLine)" } ?? "-")")
                await shot("p060-hover", settle: 0.1)
            }
            OpenViewsAutomation.press(.rightArrow, modifiers: [.option, .control])
            await pause(0.8)
            OpenViewsAutomation.press(.leftArrow, modifiers: [.option, .control, .shift])
            await pause(1.0)
            say("b6text methods folded \(c.folds.folded.sorted())")
            await shot("p060-methods")
            _ = c.performFolding("unfoldAll:")
            prefs.showFoldingRibbon = false
            await pause(0.8)
        }

        // P-072: a warning and an error, a change bar, instances boxed.
        let warn = (lines.firstIndex { $0.contains("let ") } ?? 2) + 1
        let err = (lines.lastIndex { $0.contains("return") } ?? 4) + 1
        B6TextWalkOverrides.issues = [warn: EditorLineIssue(isError: false, message: "Initialization of immutable value was never used; consider replacing with assignment to '_'"),
                                      err: EditorLineIssue(isError: true, message: "Cannot find 'value' in scope")]
        B6TextWalkOverrides.changes = [SourceChangeRegion(kind: .modified, firstLine: 2, lineCount: 3, staged: false)]
        defer { B6TextWalkOverrides.issues = nil; B6TextWalkOverrides.changes = nil }
        // The instances of the symbol at the caret.
        if let n = lines.firstIndex(where: { $0.contains("let ") }), let r = lines[n].range(of: "let ") {
            doc.buffer.setCaret(doc.buffer.document.lineStart(n) + lines[n].utf16.distance(from: lines[n].startIndex, to: r.upperBound) + 1)
            c.noteActivity()
        }
        await shot("p072-issues", settle: 1.0)
        prefs.appearance = .light
        await shot("p072-issues-light")
        prefs.appearance = .dark
    }
    #endif
}
