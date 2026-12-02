import Foundation
import YcodeIDECore

/// One inline issue of the Linux editor as `IssueLineTracker` follows it
/// (beta 6 fix round 3, bug 5): the line the pass reported and its text.
public struct EditorIssueKey: Hashable, Sendable {
    public var line: Int
    public var isError: Bool
    public var message: String

    /// A pass's issues by line, placed where the text moved them (an error
    /// wins a line it shares with a warning).
    static func place(_ issues: [Int: EditorLineIssue], in tracker: inout IssueLineTracker<EditorIssueKey>) -> [Int: EditorLineIssue] {
        tracker.receive(issues.map { (EditorIssueKey(line: $0.key, isError: $0.value.isError, message: $0.value.message), $0.key) })
        var out: [Int: EditorLineIssue] = [:]
        for (line, keys) in tracker.shown {
            guard let k = keys.first(where: \.isError) ?? keys.min(by: { $0.message < $1.message }) else { continue }
            out[line] = EditorLineIssue(isError: k.isError, message: k.message)
        }
        return out
    }
}
