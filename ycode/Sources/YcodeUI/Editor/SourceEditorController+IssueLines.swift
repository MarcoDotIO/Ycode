import AppKit
import YcodeBuild
import YcodeIDECore

/// Inline issues follow the text (beta 6 fix round, bug 5;
/// `IssueLineTracker`): an edit moves the annotations below it, a line it
/// removes drops its annotation, and a reload from disk drops them all
/// until the next build or live-issue pass hands in different issues.
extension SourceEditorController {
    /// A pass of the build's and the language service's issues for this
    /// file: shown where the text moved them, without the ones a reload
    /// dropped; new ones clear the stale look.
    func placeIssues(_ mine: [Diagnostic]) {
        let d = displayState
        let input = Set(mine)
        let fresh = input != d.issueInput
        d.issueInput = input
        d.issueLines.receive(mine.compactMap { x in x.location.map { (x, $0.line) } })
        let shown = d.issueLines.shown.mapValues { $0.sorted { ($0.severity.rawValue, $0.message) < ($1.severity.rawValue, $1.message) } }
        if shown != textView.issues { textView.issues = shown }
        if fresh {
            textView.issuesStale = false
            gutter.marks.issuesStale = false
        }
        syncIssueMarks()
    }

    /// Called before an edit replaces `range` with `replacement`.
    func moveIssues(range: NSRange, replacement: String) {
        guard !textView.issues.isEmpty else { return }
        let ns = textView.string as NSString
        let old = NSMaxRange(range) <= ns.length ? ns.substring(with: range) : ""
        let removed = IssueLineTracker<Diagnostic>.lineBreaks(old), added = IssueLineTracker<Diagnostic>.lineBreaks(replacement)
        guard removed != added else { return }
        // An edit at a line's start moves that line too (a whole line
        // deleted or inserted before it).
        var line = textView.lineIndex.line(at: range.location)
        if textView.lineIndex.range(ofLine: line)?.location == range.location { line -= 1 }
        displayState.issueLines.edited(startLine: line, removedLines: removed, addedLines: added)
        textView.issues = displayState.issueLines.shown
        syncIssueMarks()
    }

    /// The text was replaced by the disk's: the issues it knew are dropped
    /// until a build or the language service reports new ones. Every reload
    /// comes here: the editor's once-a-second look at the disk
    /// (`followDiskIfUnedited`) and the banner's Reload.
    func dropIssuesForReload() {
        displayState.issueLines.reloaded()
        guard !textView.issues.isEmpty else { return }
        textView.issues = [:]
        syncIssueMarks()
    }

    /// A build started: its issues describe the text as it is.
    public func issuesBuildStarted() { displayState.issueLines.forget() }

    /// The current-line band after an edit (fix round 3): typing changes
    /// the selection before the editor re-indexes its lines, so the band's
    /// line was found in the old index (after Delete joined two lines it
    /// stayed one line below the caret). Found again in the new index.
    func caretLineAfterEdit() {
        let caret = fileURL == nil && textView.string.isEmpty ? nil : currentLine
        if textView.caretLine != caret { textView.caretLine = caret }
        if gutter.caretLine != caret { gutter.caretLine = caret }
    }

    /// The lines that show an issue annotation now (tests).
    public var issueAnnotationLines: [Int] { textView.issues.keys.sorted() }
}
