import Foundation

/// Per-workspace interface state kept in the workspace's user data
/// (`reference-ui-5.md` §3.5, §4.3, §5.1): the Start Page's Recent Files
/// (L9), the project navigator's expanded rows (N4), the run
/// destination remembered per scheme (T1), and the editors and inspector
/// restored on reopen (`workspace-window.md` W7.1).
///
/// Stored as JSON at
/// `<container>/xcuserdata/<user>.xcuserdatad/ycode-ui-state.json`
/// (packages: `.swiftpm/xcode/xcuserdata/…`), next to the bookmarks.
public struct WorkspaceUserState: Codable, Equatable, Sendable {
    /// Files opened in the editor, oldest first (absolute paths).
    public var recentFiles: [String] = []
    /// Expansion keys of the project navigator's expanded rows; nil until
    /// the user has expanded or collapsed something (first open).
    public var expandedRows: [String]?
    /// Scheme name → the destination the user chose: its identifier
    /// (simulators, devices) or else its specifier.
    public var destinations: [String: String] = [:]
    /// The debug area's height when last shown (reference-ui-5.md §8.2);
    /// nil until it has been shown and resized or hidden.
    public var debugAreaHeight: Double?
    /// The editors when the window closed (`WorkspaceEditorLayout`,
    /// `workspace-window.md` W7.1); nil before the first close.
    public var editorLayout: WorkspaceEditorLayout?
    /// The inspector's visibility and tab when the window closed (W7.1).
    public var inspector: WorkspaceInspectorState?
    /// The Linux window's frame when it closed: x, y, width, height (x and y
    /// nil where the window system gives no position: Wayland). P-034.
    public var windowFrame: WindowFrame?

    /// A window's frame as the user data keeps it.
    public struct WindowFrame: Codable, Equatable, Sendable {
        public var x: Double?
        public var y: Double?
        public var width: Double
        public var height: Double
        public init(x: Double?, y: Double?, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    public init() {}

    /// How many recent files are kept.
    public static let recentFileLimit = 20

    /// The state file for a container.
    public static func fileURL(container: URL, isPackage: Bool, user: String = NSUserName()) -> URL {
        let base = isPackage ? container.appendingPathComponent(".swiftpm/xcode") : container
        return base.appendingPathComponent("xcuserdata/\(user).xcuserdatad/ycode-ui-state.json")
    }

    /// Reads the file; a missing or unreadable file is the empty state.
    public static func load(from url: URL) -> WorkspaceUserState {
        guard let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return s
    }

    public func save(to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(self).write(to: url, options: .atomic)
    }

    /// Records an opened file (most recent last), keeping the newest
    /// `recentFileLimit`.
    public mutating func noteRecentFile(_ path: String) {
        recentFiles.removeAll { $0 == path }
        recentFiles.append(path)
        if recentFiles.count > Self.recentFileLimit { recentFiles.removeFirst(recentFiles.count - Self.recentFileLimit) }
    }

    /// Recent files that still exist.
    public var existingRecentFiles: [String] { recentFiles.filter { FileManager.default.fileExists(atPath: $0) } }
}
