import Foundation

/// Where an editor draws its inline issues while the text changes (beta 6
/// fix rounds 1 and 3, bug 5; `parity-inventory.md` P-072). Both IDEs use it.
///
/// Each issue keeps the line the text moved it to:
/// - an edit moves the issues below it by the lines it added or removed,
///   and drops an issue on a line it removed;
/// - a reload from disk drops every issue it knew: they describe text that
///   is no longer there;
/// - the issues handed in again (every pass of the build's and the
///   language service's issues, which also changes when the live issues
///   do) keep those places. An issue handed in for the first time shows on
///   its own line.
/// - A build start forgets the places: the build's issues describe the
///   text as it is.
///
/// Lines are 1-based.
public struct IssueLineTracker<Issue: Hashable>: Equatable {
    /// The issues shown and the lines the text moved them to.
    public private(set) var placed: [Issue: Int] = [:]
    /// The issues an edit or a reload dropped.
    public private(set) var dropped: Set<Issue> = []

    public init() {}

    /// What the editor draws, by line.
    public var shown: [Int: [Issue]] {
        var out: [Int: [Issue]] = [:]
        for (issue, line) in placed { out[line, default: []].append(issue) }
        return out
    }

    /// The issues of a pass, each with the line it reports. Returns true
    /// when what is shown changed.
    @discardableResult
    public mutating func receive(_ issues: [(issue: Issue, line: Int)]) -> Bool {
        let before = placed
        var next: [Issue: Int] = [:]
        var stillDropped = Set<Issue>()
        for (issue, line) in issues {
            if dropped.contains(issue) {
                stillDropped.insert(issue)
            } else {
                next[issue] = placed[issue] ?? line
            }
        }
        placed = next
        dropped = stillDropped
        return placed != before
    }

    /// An edit after `startLine` (the line it starts on; the line before,
    /// when it starts at a line's beginning), removing `removedLines` line
    /// breaks and adding `addedLines`.
    public mutating func edited(startLine: Int, removedLines: Int, addedLines: Int) {
        guard removedLines != 0 || addedLines != 0 else { return }
        for (issue, line) in placed {
            guard let moved = Self.shift(line, startLine: startLine, removedLines: removedLines, addedLines: addedLines) else {
                placed[issue] = nil
                dropped.insert(issue)
                continue
            }
            placed[issue] = moved
        }
    }

    /// The text was replaced from disk: nothing shown until new issues come.
    public mutating func reloaded() {
        dropped.formUnion(placed.keys)
        placed = [:]
    }

    /// A build started: its issues describe the text as it is.
    public mutating func forget() {
        placed = [:]
        dropped = []
    }

    /// A line after an edit: lines up to `startLine` stay; lines the edit
    /// removed are gone (nil); lines after it move by the difference.
    public static func shift(_ line: Int, startLine: Int, removedLines: Int, addedLines: Int) -> Int? {
        if line <= startLine { return line }
        if line <= startLine + removedLines { return nil }
        return line + addedLines - removedLines
    }

    /// The line breaks in a piece of UTF-16 text.
    public static func lineBreaks(_ s: String) -> Int { s.utf16.reduce(0) { $0 + ($1 == 10 ? 1 : 0) } }
}
