import Foundation
import Observation
import YcodeBuild
import YcodeIDECore

/// The app's state: the Welcome screen or one open workspace (L1 opens one
/// workspace per window and one window). A container comes from the
/// command line (`ycode-ide <path>`), the Welcome screen's recent list, or
/// File ▸ Open…, which asks for a path in a sheet: OpenViews has no file
/// dialog yet (its R13 brings the desktop portal's), and the macOS build
/// uses the same sheet so both shells behave alike.
@MainActor
@Observable
public final class ShellAppModel {
    public private(set) var workspace: WorkspaceShellModel?
    /// The Open dialog is up (File ▸ Open…).
    public var isOpenSheetShown = false
    public var openPath = ""
    /// Why the last open failed.
    public private(set) var openError: String?
    public private(set) var recent: [URL] = []
    /// The New Project sheet, while it is up.
    public var newProject: NewProjectShellModel?
    /// The New File sheet, while it is up (P-187; ShellAppModel+NewItems.swift).
    public var newFile: NewFileShellModel?
    /// Closes the active workspace window when more than one is open (P-022;
    /// the view layer installs it); false when it did not.
    @ObservationIgnored public var closeActiveWorkspaceWindow: () -> Bool = { false }
    /// The Clone sheet, while it is up.
    public var clone: CloneShellModel?
    /// The About sheet is up.
    public var isAboutShown = false
    /// The simulator runtime wizard, while it is up (Window ▸ Downloads, first launch).
    public var runtimeSetup: RuntimeSetupSession?
    @ObservationIgnored public var runtimeDefaults: UserDefaults = .standard
    /// An alert to show.
    public var notice: ShellNotice?
    /// Hands a URL to the desktop (the views install the toolkit's opener).
    @ObservationIgnored public var openExternally: (URL) -> Void = { _ in }
    /// The Organizer window's model (Window ▸ Organizer; ShellAppModel+Organizer.swift).
    @ObservationIgnored public let organizer = OrganizerShellModel()
    /// Device Hub (ShellAppModel+DeviceHub.swift).
    @ObservationIgnored public let deviceHub = DeviceHubShellModel()
    /// Opens a window scene by id (the views install the toolkit's action).
    @ObservationIgnored public var openWindow: (String) -> Void = { _ in }
    /// Where New Project remembers its choices (tests pass their own).
    @ObservationIgnored public var newProjectDefaults: UserDefaults = .standard
    /// Welcome's window scene (Window ▸ Welcome to Ycode opens it, P-216).
    nonisolated public static let welcomeWindowID = "welcome"
    /// The workspace windows on screen (the views count them in and out).
    public var workspaceWindowCount = 0
    /// Counts successful opens, so Welcome can close after one even while
    /// a workspace window stays (Welcome beside a workspace, P-216).
    public private(set) var openCount = 0

    /// The app's windows, for routing sheets and alerts.
    public enum ShellWindow: Sendable { case welcome, workspace }

    /// Whether `window` presents the app's sheets and alerts (Open, Clone,
    /// About, notices, unsaved changes): a workspace window always; Welcome
    /// only while no workspace window is open, so Welcome beside a
    /// workspace never doubles them.
    public func presents(in window: ShellWindow) -> Bool { window == .workspace || workspaceWindowCount == 0 }

    /// New Project's sheet is always on a workspace window (P-177): from
    /// Welcome, an empty workspace window opens behind it, as on macOS
    /// (`templates.md`, the template sheet in an empty workspace window),
    /// and Welcome closes (P-023).
    public func presentsNewProject(in window: ShellWindow) -> Bool { window == .workspace }

    /// Window ▸ Welcome to Ycode (⇧⌘1, P-216): Welcome's window beside the
    /// workspace; the workspace stays open.
    public func showWelcome() { openWindow(Self.welcomeWindowID) }

    /// What waits for an answer about unsaved changes.
    public enum PendingClose: Equatable, Sendable {
        case closeWorkspace, quit
        case open(String)
    }
    /// The prompt for unsaved changes is up, for this.
    public private(set) var pendingClose: PendingClose?
    /// Workspaces start sourcekit-lsp for live issues (the app sets it).
    @ObservationIgnored public var startsLanguageService = false
    /// Ends the app after the prompt (the view layer's; tests record it).
    @ObservationIgnored public var terminateApp: () -> Void = {}

    @ObservationIgnored let recentProjects: RecentProjects
    @ObservationIgnored let makeEngine: () -> BuildEngine

    public init(recentProjects: RecentProjects = .shared, engine: @escaping () -> BuildEngine = { ShellBuildSetup.engine() }) {
        self.recentProjects = recentProjects
        makeEngine = engine
        recent = recentProjects.urls
    }

    /// The container path given on the command line: the first argument
    /// that is not an option. A user-defaults pair (`-Key value`, a capital
    /// after the dash) is skipped whole. Relative paths resolve against the
    /// working directory.
    public static func launchPath(_ arguments: [String] = CommandLine.arguments,
                                  workingDirectory: String = FileManager.default.currentDirectoryPath) -> String? {
        var i = 1
        while i < arguments.count {
            let a = arguments[i]
            i += 1
            if a.hasPrefix("-") {
                if a.dropFirst().first?.isUppercase == true { i += 1 }
                continue
            }
            return a.hasPrefix("/") ? a : (workingDirectory as NSString).appendingPathComponent(a)
        }
        return nil
    }

    /// Opens a container. Returns whether it opened; else `openError` says why.
    @discardableResult
    public func open(path: String) -> Bool {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let expanded = (trimmed as NSString).expandingTildeInPath
        guard !expanded.isEmpty else {
            openError = "Enter the path of a project, workspace or package."
            return false
        }
        let url = URL(fileURLWithPath: expanded)
        if workspace?.hasUnsavedChanges == true {
            pendingClose = .open(expanded)
            isOpenSheetShown = false
            return true
        }
        do {
            workspace = try WorkspaceShellModel(url: url, engine: makeEngine())
            workspace?.debug.restoreBreakpoints()
            workspace?.restoreWindowLayout()   // editors and inspector (W7.1)
            if startsLanguageService { workspace?.startLanguageService() }
            openError = nil
            isOpenSheetShown = false
            openCount += 1
            recentProjects.note(url)
            recent = recentProjects.urls
            return true
        } catch {
            openError = "\(url.lastPathComponent) is not a project, workspace or package folder."
            return false
        }
    }

    /// File ▸ Close Project / Workspace / Package: back to Welcome, after
    /// asking about unsaved changes.
    public func closeWorkspace() {
        guard workspace?.hasUnsavedChanges != true else {
            pendingClose = .closeWorkspace
            return
        }
        discardWorkspace()
    }

    private func discardWorkspace() {
        workspace?.saveWindowLayout()   // kept for the next open (W7.1)
        workspace?.stopLanguageService()
        workspace?.previewCanvas.stop()
        workspace?.stop()
        workspace = nil
        recent = recentProjects.urls
    }

    /// The app is asked to quit: true if it may; false after raising the
    /// prompt about unsaved changes.
    public func shouldQuit() -> Bool {
        guard workspace?.hasUnsavedChanges == true else {
            workspace?.saveWindowLayout()   // kept for the next open (W7.1)
            return true
        }
        pendingClose = .quit
        return false
    }

    /// What the prompt about unsaved changes offers.
    public enum CloseAnswer: Sendable { case saveAll, discard, cancel }

    /// The prompt's answer. Save All that needs the user (a change on disk,
    /// an error) keeps everything open and shows why.
    public func answerClose(_ answer: CloseAnswer) {
        guard let pending = pendingClose else { return }
        pendingClose = nil
        switch answer {
        case .cancel: return
        case .saveAll: if workspace?.saveAll() == false { return }
        case .discard: workspace?.discardAllRecoveryCopies()
        }
        switch pending {
        case .closeWorkspace: discardWorkspace()
        case .quit:
            workspace?.saveWindowLayout()
            workspace?.stop()
            terminateApp()
        case .open(let path):
            discardWorkspace()
            open(path: path)
        }
    }

    public func showOpenSheet() {
        openError = nil
        isOpenSheetShown = true
    }

    /// The error was shown.
    public func clearOpenError() { openError = nil }

    /// File ▸ Open Recent ▸ Clear Menu (also the Welcome list).
    public func clearRecent() {
        recentProjects.clear()
        recent = recentProjects.urls
    }

    public func isEnabled(_ c: ShellCommand) -> Bool {
        switch c {
        case .open, .welcome, .newProject, .about, .help, .releaseNotes, .reportBug, .swiftBook, .clone, .downloads, .organizer: true
        case .closeWorkspace: workspace != nil
        default: menuCoverageOverride(c.action.selector, tag: c.action.tag) ?? workspace?.isEnabled(c) ?? false   // ShellMenuCoverage.swift (P-213)
        }
    }

    public func perform(_ c: ShellCommand) {
        switch c {
        case .open: showOpenSheet()
        // P-187: the compact picker first; with a workspace open, Quick New
        // Project's in-window panel (P-180, ShellPopoverModel.swift).
        case .newProject: if let w = workspace { w.showQuickNewProject() } else { showNewProjectPicker() }
        case .closeWorkspace: closeWorkspace()
        case .welcome: showWelcome()
        case .about: isAboutShown = true
        case .help: openLink(ProductIdentity.helpURL)
        case .releaseNotes: openLink(ProductIdentity.releasesURL)
        case .reportBug: openLink(ProductIdentity.bugReportURL())
        case .swiftBook: if let u = URL(string: "https://docs.swift.org/swift-book/") { openLink(u) }
        case .clone: showClone()
        case .downloads: showRuntimeSetup()
        case .organizer: showOrganizer()
        default: workspace?.perform(c)
        }
    }

    /// The command's title in the current context.
    public func title(_ c: ShellCommand) -> String { c.title(in: workspace?.menuContext) }

    /// A toggle's check mark (nil: the command is not a toggle).
    public func isChecked(_ c: ShellCommand) -> Bool? { workspace.flatMap { $0.debug.isChecked(c) ?? $0.isPreviewCommandChecked(c) } }
}
