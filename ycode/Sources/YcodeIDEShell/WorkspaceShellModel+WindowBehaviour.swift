import Foundation
import YcodeBuild
import YcodeIDECore

/// The Linux window's behaviour that follows the macOS IDE's (P-034): each
/// scheme remembers the destination chosen for it, in the same user data
/// (`WorkspaceUserState.destinations`, keyed by the destination's
/// identifier or else its specifier, as `WorkspaceWindowController.menuKey`),
/// so changing the scheme brings its destination back (L-020).
extension WorkspaceShellModel {
    /// The scheme changed: its remembered destination, if any, is chosen.
    func schemeChanged(from old: String?) {
        guard scheme != old, !IDEProcess.isTestProcess, let s = scheme, let url = userStateURL else { return }
        let state = WorkspaceUserState.load(from: url)
        guard let key = state.destinations[s], let d = destinations.first(where: { Self.destinationKey($0) == key }), d != destination else { return }
        restoringDestination = true
        destination = d
        restoringDestination = false
    }

    /// A destination was chosen: remembered for the current scheme.
    func destinationChosen() {
        guard !restoringDestination, !IDEProcess.isTestProcess, let d = destination, let url = userStateURL else { return }
        var state = WorkspaceUserState.load(from: url)
        let key = Self.destinationKey(d)
        guard state.destinations[scheme ?? ""] != key else { return }
        state.destinations[scheme ?? ""] = key
        state.save(to: url)
    }

    /// The key a destination is remembered by: its identifier, else its specifier.
    nonisolated static func destinationKey(_ d: Destination) -> String { d.identifier ?? d.specifier }
}
