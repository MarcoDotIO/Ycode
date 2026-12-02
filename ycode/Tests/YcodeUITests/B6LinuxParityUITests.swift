import AppKit
import CYcodeTestOffscreen
import Foundation
import Testing
import YcodeBuild
@testable import YcodeIDECore
import YcodeIDEShell
@testable import YcodeUI

private let worktree = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent()

/// B6-LINUX (1.0.0-beta.6) on macOS: the Linux IDE's Bookmark navigator
/// (P-050), Find navigator scope menu (P-053), File inspector (P-095) and
/// menu commands (P-213) against the macOS IDE's own, for the same
/// workspace. Every window stays off the displays (the offscreen guard);
/// pictures go to `.build-ide/b6-shots/`.
@MainActor
@Suite(.serialized) struct B6LinuxParityUITests {
    func pump(_ s: Double = 0.05) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }

    /// A package with two sources (as the Linux shell tests' `TempPackage`).
    func package() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("ycode-b6linux-\(UUID().uuidString)").appendingPathComponent("Demo")
            .resolvingSymlinksInPath()
        let fm = FileManager.default
        try fm.createDirectory(at: u.appendingPathComponent("Sources/Demo"), withIntermediateDirectories: true)
        try "// swift-tools-version: 6.0\nimport PackageDescription\nlet package = Package(name: \"Demo\")\n"
            .write(to: u.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        try "struct Greeting {\n    var name: String\n    var text: String { \"Hello, \\(name)\" }\n}\n"
            .write(to: u.appendingPathComponent("Sources/Demo/Greeting.swift"), atomically: true, encoding: .utf8)
        try "print(Greeting(name: \"x\").text)\n".write(to: u.appendingPathComponent("Sources/Demo/main.swift"), atomically: true, encoding: .utf8)
        return u
    }

    func window(_ url: URL) throws -> WorkspaceWindowController {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        _ = NSApplication.shared
        let wc = WorkspaceWindowController(session: WorkspaceSession(model: try WorkspaceModel(url: url)), loadDestinations: false,
                                           startLanguageService: false, openFirstFile: false, userStateURL: nil)
        wc.window?.setContentSize(NSSize(width: 1400, height: 880))
        wc.showWindow(nil)
        wc.window?.contentView?.layoutSubtreeIfNeeded()
        pump()
        return wc
    }

    func shot(_ v: NSView, _ name: String) {
        let dir = worktree.appendingPathComponent(".build-ide/b6-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        v.layoutSubtreeIfNeeded()
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("macos-b6linux-\(name).png"))
    }

    /// The macOS outline's titles, depth first.
    static func titles(_ items: [OutlineItem]) -> [String] { items.flatMap { [$0.title] + titles($0.children) } }

    // MARK: P-050

    /// The same bookmarks list the same rows on both IDEs (the shared store).
    @Test func bookmarkRowsMatchTheLinuxNavigator() throws {
        let url = try package()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let wc = try window(url)
        defer { wc.window?.close() }
        let file = url.appendingPathComponent("Sources/Demo/Greeting.swift").path
        wc.open(path: file, line: 2)
        pump()
        #expect(wc.addLineBookmark() != nil && wc.addFileBookmark() != nil)
        let mac = Self.titles(wc.navigator.rows(2))
        let linux = try WorkspaceShellModel(url: url, engine: PackageBuildEngine())
        #expect(linux.bookmarkRows.map(\.title) == mac)
        #expect(mac == ["Greeting.swift", "Greeting.swift", "var name: String — line 2"])
        // Mark as Done on one side shows on the other (the check at the row's end).
        if let b = wc.bookmarks.all.first(where: { $0.line != nil }) { wc.bookmarks.setDone(b, true) }
        let again = try WorkspaceShellModel(url: url, engine: PackageBuildEngine())
        #expect(again.bookmarkRows.last?.trailingSymbol == "checkmark.circle.fill")
        #expect(CommandTable.navigators[ShellNavigator.bookmarks.selectorIndex] == "Bookmarks")
        wc.navigator.select(2)
        pump(0.2)
        shot(wc.navigator.view, "bookmarks")
    }

    // MARK: P-053

    /// The scope pop-up lists the same items (Containing Groups of the open file).
    @Test func findScopeMenuMatchesTheLinuxNavigator() throws {
        let url = try package()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let wc = try window(url)
        defer { wc.window?.close() }
        let file = url.appendingPathComponent("Sources/Demo/main.swift").path
        wc.open(path: file, line: nil)
        wc.navigator.select(3)
        pump(0.2)
        wc.navigator.rebuildScopeMenu()
        let mac = (wc.navigator.findScope.menu?.items ?? []).filter { !$0.isSeparatorItem }.map(\.title)
        let linux = try WorkspaceShellModel(url: url, engine: PackageBuildEngine())
        linux.open(file)
        let entries = linux.findScopeMenu.compactMap { e -> String? in
            switch e {
            case .item(let t, _, _): t
            case .heading(let t): t
            case .separator: nil
            }
        }
        #expect(entries == mac)
        shot(wc.navigator.view, "find")
    }

    // MARK: P-095

    /// The File inspector's sections and keys are the macOS inspector's.
    @Test func fileInspectorSectionsMatchTheLinuxInspector() throws {
        let url = try package()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let wc = try window(url)
        defer { wc.window?.close() }
        let file = url.appendingPathComponent("Sources/Demo/Greeting.swift").path
        wc.open(path: file, line: nil)
        wc.inspector.select(0)
        pump(0.2)
        let linux = try WorkspaceShellModel(url: url, engine: PackageBuildEngine())
        linux.open(file)
        #expect(linux.fileInspector.map(\.title) == wc.inspector.sectionTitles)
        shot(wc.inspector.view, "file-inspector")
    }
}
