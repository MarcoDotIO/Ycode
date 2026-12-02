import Foundation
import Observation
import YcodeIDECore
import YcodeProject

/// What the Linux File inspector's controls keep between redraws (P-095):
/// the Target Membership rows selected for "−", and the Text Encoding and
/// Line Endings choices shown (the macOS pop-ups only show the choice).
@MainActor
@Observable
public final class ShellFileInspectorState {
    /// Target Membership rows selected for "−" (target IDs), and the file
    /// they were selected on: they count only while that file is inspected.
    public var selectedMemberships: Set<String> = []
    public var selectedMembershipsPath: String?
    /// The pop-ups' chosen items by key ("Text Encoding", "Line Endings").
    public var chosen: [String: Int] = [:]

    public init() {}
}

/// The File inspector's controls on Linux (P-095), as the macOS inspector's
/// (`InspectorAreaController.fileInspector`): Name renames the file, the
/// pop-ups open, Full Path's arrow shows the file in the file manager,
/// Target Membership lists the targets that hold the file (select one for
/// "−"; "+" lists the others), and Text Settings' Indent Using and widths
/// change the editing preferences.
extension WorkspaceShellModel {
    /// The file or folder the File inspector shows.
    public var inspectedPath: String? { inspectedFolder ?? document?.path }

    /// Name ▸ Return: renames the file through the project navigator's
    /// rename (the project's reference and the file on disk), and the
    /// inspector follows it. False when nothing changed.
    @discardableResult
    public func renameInspectedFile(to name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard let path = inspectedPath, !name.isEmpty, !name.contains("/"), name != (path as NSString).lastPathComponent,
              let id = root.idPath(to: path)?.last else { return false }
        return renameNavigatorRow(id, to: name) != nil
    }

    /// Full Path's arrow: the file selected in the file manager.
    public func revealInspectedFile() {
        guard let path = inspectedPath else { return }
        navigatorState.revealInFiles(URL(fileURLWithPath: path))
    }

    /// A pop-up's items, as the macOS inspector lists them.
    public func inspectorPopUpItems(_ key: String, title: String) -> [String] {
        switch key {
        case "Text Encoding": WorkspaceChrome.textEncodingItems
        case "Line Endings": WorkspaceChrome.lineEndingItems
        case "Indent Using": ["Spaces", "Tabs"]
        default: [title]
        }
    }

    /// The item a pop-up shows (its title when nothing was chosen).
    public func inspectorPopUpTitle(_ key: String, title: String) -> String {
        guard let i = fileInspectorState.chosen[key] else { return title }
        let items = inspectorPopUpItems(key, title: title)
        return items.indices.contains(i) ? items[i] : title
    }

    /// A pop-up item chosen: Indent Using sets the preference; the others
    /// show the choice, as on macOS.
    public func chooseInspectorPopUp(_ key: String, title: String, index: Int) {
        let items = inspectorPopUpItems(key, title: title)
        guard items.indices.contains(index) else { return }
        if key == "Indent Using" {
            Preferences.shared.indentWithTabs = items[index] == "Tabs"
            return
        }
        if key == "Text Encoding" || key == "Line Endings" { fileInspectorState.chosen[key] = index }
    }

    /// Widths ▸ Tab / Indent: 1 to 16, as the macOS steppers.
    public func setInspectorWidth(_ title: String, _ value: Int) {
        let v = min(16, max(1, value))
        if title == "Tab" { Preferences.shared.tabWidth = v } else { Preferences.shared.indentWidth = v }
    }

    // MARK: Target Membership

    /// The project whose tree holds `path`, with its path.
    func projectHolding(_ path: String) -> (path: String, project: PBXProj)? {
        for (projPath, proj) in session.model.projects.sorted(by: { $0.key < $1.key }) {
            let dir = proj.projectDirectory(xcodeprojURL: URL(fileURLWithPath: projPath))
            if proj.place(ofFile: path, projectDirectory: dir) != nil { return (projPath, proj) }
        }
        return nil
    }

    /// Target Membership "+" / "−": edits the project and saves it.
    @discardableResult
    public func setTargetMembership(of path: String, target: String, member: Bool) -> Bool {
        let p = URL(fileURLWithPath: path).standardizedFileURL.path
        guard let (projPath, found) = projectHolding(p) else { return false }
        var proj = found
        let dir = proj.projectDirectory(xcodeprojURL: URL(fileURLWithPath: projPath))
        guard proj.setMembership(ofFile: p, target: target, member: member, projectDirectory: dir) else { return false }
        applyNavigator(project: projPath, proj, moved: [:], touched: [])
        return true
    }

    /// A Target Membership row clicked: selected for "−", or deselected.
    /// Rows selected on another file are dropped first.
    public func toggleMembershipSelection(_ targetID: String) {
        let s = fileInspectorState
        if s.selectedMembershipsPath != inspectedPath {
            s.selectedMemberships = []
            s.selectedMembershipsPath = inspectedPath
        }
        if !s.selectedMemberships.insert(targetID).inserted { s.selectedMemberships.remove(targetID) }
    }

    /// The rows selected for "−" on the inspected file (none when they were
    /// selected on another file).
    public var membershipSelection: Set<String> {
        let s = fileInspectorState
        return s.selectedMembershipsPath == inspectedPath ? s.selectedMemberships : []
    }

    /// The inspected file's memberships.
    public var inspectedMemberships: [TargetMembership] {
        guard let path = inspectedPath else { return [] }
        let root = Preferences.shared.sourceControlEnabled ? sourceControl.repository?.root : nil
        return FileInspectorInfo.make(for: URL(fileURLWithPath: path), in: session.model, repositoryRoot: root).memberships
    }

    /// "+"'s menu: the targets that do not hold the file (a disabled "No
    /// Other Targets" when every target does): (title, target ID, enabled).
    public var addMembershipMenu: [(title: String, targetID: String?, enabled: Bool)] {
        let others = inspectedMemberships.filter { !$0.isMember }
        guard !others.isEmpty else { return [("No Other Targets", nil, false)] }
        return others.map { ($0.name, $0.targetID, $0.isEditable) }
    }

    /// "+": the file joins a target.
    public func addInspectedMembership(_ targetID: String) {
        guard let path = inspectedPath else { return }
        setTargetMembership(of: path, target: targetID, member: true)
    }

    /// "−": the file leaves the selected targets.
    public func removeSelectedMemberships() {
        guard let path = inspectedPath else { return }
        for id in membershipSelection.sorted() { setTargetMembership(of: path, target: id, member: false) }
        fileInspectorState.selectedMemberships = []
    }

    /// Whether "−" can act (a selected target the file's membership can change in).
    public var canRemoveSelectedMemberships: Bool {
        let s = membershipSelection
        return !s.isEmpty && inspectedMemberships.contains { s.contains($0.targetID) && $0.isEditable && $0.isMember }
    }
}
