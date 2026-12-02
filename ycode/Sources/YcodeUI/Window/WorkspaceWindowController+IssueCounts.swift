import AppKit
import YcodeIDECore

/// The toolbar's issue counts (beta 6 fix round 3, bug 5): the activity
/// view's ✕ and ⚠ and the issue capsule count the shown issues plus the
/// Issue navigator's stale ones. They were counted only when the issues
/// changed: a build's issues arrive while the navigator still counts the
/// last build's as its own (`isBuilding`), and the build's end, which
/// retires them, did not count again, so ✕1 ⚠2 stayed after a clean build.
extension WorkspaceWindowController {
    func refreshIssueCounts() {
        let shown = session.displayedIssues
        activityView.errors = shown.filter { $0.severity == .error }.count
        activityView.warnings = shown.filter { $0.severity == .warning }.count
        let counts = navigator.issueModel.capsuleCounts(fresh: shown)
        issueCapsule.errors = counts.errors
        issueCapsule.warnings = counts.warnings
        issueCapsule.failedTests = session.failedTestCount
    }

    /// A build started: every editor's issues describe the text as it is
    /// again (`IssueLineTracker.forget`).
    func editorsIssuesBuildStarted() {
        for e in editorArea.allEditors { e.issuesBuildStarted() }
    }
}
