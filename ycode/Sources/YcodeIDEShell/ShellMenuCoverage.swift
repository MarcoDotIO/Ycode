import Foundation
import Observation
import YcodeBuild
import YcodeEditorKit
import YcodeIDECore

/// What the coverage layer keeps between menu choices.
@MainActor
@Observable
public final class ShellMenuCoverageState {
    /// Bumped by View ▸ Navigators ▸ Filter in Navigator so the bottom
    /// bar's field takes the keyboard.
    public internal(set) var filterFocusCount = 0
    /// Product ▸ Delete Derived Data…'s question, while it is asked: the
    /// folder and the alert's texts.
    public internal(set) var deleteDerivedData: (folder: URL, title: String, message: String)?

    public init() {}
}

/// Menu-bar items the Linux IDE performs by their `CommandTable` action
/// (P-213, beta 6: the items the macOS IDE enables with a Swift file
/// focused), each from the workspace's shared models and the same shared
/// code the macOS IDE calls (`TextCommands`, `SwiftFormatTool`,
/// `IDEToolActions`, `FindScope`). `ShellMenuModel` asks here after the
/// `ShellCommand`s and before the structured editors' and the app's own
/// actions. The items that wait for another workstream's feature are named
/// in `docs/beta6/b6-linux.md`.
extension ShellAppModel {
    /// Whether a table action applies now, and its check mark; nil for an
    /// action this layer does not perform.
    public func menuCoverageState(_ action: String, tag: Int) -> (enabled: Bool, checked: Bool)? {
        // The view layer performs these (`ShellMenus.perform`, OpenViews'
        // window controls and panels, owner decision 17).
        if MenuCoverage.viewLayerActions.contains(action) { return (true, false) }
        guard let w = workspace else { return nil }
        if let on = w.bookmarkActionState(action) { return (on, false) }   // ShellBookmarks.swift (P-050)
        let source = w.editor != nil && w.structuredEditor == nil
        let editable = source && w.editor?.readOnlyReason == nil && w.editor?.buffer.isReadOnly == false
        switch action {
        // Edit
        case "copyFileAndLine:", "copySymbolName:", "copyQualifiedSymbolName:": return (source, false)
        case "uppercaseWord:", "lowercaseWord:", "capitalizeWord:": return (editable, false)
        case "paste:", "pasteAndPreserveFormatting:": return (editable && MenuCoverage.readClipboard != nil, false)
        // Editor ▸ Structure (the other Structure, Selection and Font Size
        // items are B6-EDITING's, `WorkspaceShellModel+EditingCommands.swift`)
        case "formatFile:", "formatSelection:": return (editable && w.document?.path.hasSuffix(".swift") == true, false)
        // Editor ▸ Syntax Coloring: checked on the override, Default for
        // File Type while there is none (as macOS).
        case "setSyntaxColoring:":
            guard source, let b = w.editor?.buffer else { return (false, false) }
            return (true, WorkspaceShellModel.syntaxColoring(tag: tag) == b.coloringOverride)
        // Find
        case "findAndReplaceInWorkspace:": return (true, false)
        case "findInSelectedGroups:": return (w.coverageSelectedPath != nil, false)
        // File
        case "newFileFromClipboard:": return (MenuCoverage.clipboardHasText && w.isNavigatorCommandEnabled(.newEmptyFile, rows: []), false)
        case "showInFinder:": return (true, false)
        case "openWithExternalEditor:": return (w.document != nil, false)
        case "resolvePackages:": return (w.session.model.kind == .package && !w.isBusy, false)
        // Navigate
        case "jumpToSelection:": return (source, false)
        case "openInNextEditorPane:": return (w.coverageSelectedPath != nil || w.document != nil, false)
        // Product
        case "buildForRunning:", "buildForTesting:", "buildForProfiling:": return (!w.isBusy, false)
        case "runWithoutBuilding:": return (!w.isBusy, false)
        case "copyBuildFolderPath:", "showBuildFolderInFinder:", "deleteDerivedData:": return (!w.isBusy, false)
        case "chooseScheme:", "chooseDestination:", "showAllRunDestinations:": return (true, false)
        case "selectNextScheme:", "selectPreviousScheme:": return (!w.schemes.isEmpty, false)
        // View
        case "showInspector:" where tag == ShellLanguageFeatures.InspectorTab.history.rawValue: return (true, false)
        case "filterInNavigator:": return (true, false)
        // Help
        case "searchDocumentationForSelection:": return (source, false)
        // Debug
        case "createColumnBreakpoint:": return (source, false)
        case "createTestFailureBreakpoint:":
            let f = w.session.testFailureFilter
            return (f != nil && !(w.session.breakpoints.exceptionFilters.contains(f!)), false)
        case "reloadConsole:": return (true, false)
        default: return nil
        }
    }

    /// Items whose `ShellCommand` state the macOS IDE decides otherwise:
    /// Find Next / Previous with a source file, as macOS enables them
    /// (P-003); with no query yet they show the find bar
    /// (`performMenuCoverageOverride`). `isEnabled(_:)` asks here, so the
    /// menu and the command agree.
    public func menuCoverageOverride(_ action: String, tag: Int) -> Bool? {
        guard let w = workspace else { return nil }
        switch (action, tag) {
        case ("performFindPanelAction:", 2), ("performFindPanelAction:", 3): return w.editor != nil && w.structuredEditor == nil
        default: return nil
        }
    }

    /// Performs an overridden item when its command would do nothing: Find
    /// Next / Previous with no query show the find bar. False otherwise.
    public func performMenuCoverageOverride(_ action: String, tag: Int) -> Bool {
        guard let w = workspace, action == "performFindPanelAction:", tag == 2 || tag == 3, w.findBar.query.isEmpty,
              menuCoverageOverride(action, tag: tag) == true else { return false }
        w.perform(.find)
        return true
    }

    /// Performs a table action (`menuCoverageState` says which); false
    /// when it is not one.
    @discardableResult
    public func performMenuCoverage(_ action: String, tag: Int) -> Bool {
        guard let w = workspace, menuCoverageState(action, tag: tag)?.enabled == true else { return false }
        if w.performBookmarkAction(action) { return true }
        switch action {
        case "copyFileAndLine:": if let s = w.coverageFileAndLine { ShellPasteboard.copy(s) }
        case "copySymbolName:", "copyQualifiedSymbolName:":
            if let s = w.coverageSymbolName(qualified: action == "copyQualifiedSymbolName:") { ShellPasteboard.copy(s) }
        case "uppercaseWord:", "lowercaseWord:", "capitalizeWord:": w.transformWords(action)
        case "paste:", "pasteAndPreserveFormatting:":
            if let text = MenuCoverage.readClipboard?(), !text.isEmpty { w.editor?.buffer.paste(text); w.coverageSyncEdited() }
        case "formatFile:", "formatSelection:": Task { await w.formatWithSwiftFormat(selectionOnly: action == "formatSelection:") }
        case "setSyntaxColoring:": w.editor?.buffer.setColoringLanguage(WorkspaceShellModel.syntaxColoring(tag: tag))
        case "findAndReplaceInWorkspace:": w.showFindAndReplaceInWorkspace()
        case "findInSelectedGroups:": w.findInSelectedGroups()
        case "newFileFromClipboard:": w.newFileFromClipboard()
        case "showInFinder:": w.navigatorState.revealInFiles(URL(fileURLWithPath: w.document?.path ?? w.session.model.url.path))
        case "openWithExternalEditor:": if let p = w.document?.path { openExternally(URL(fileURLWithPath: p)) }
        case "resolvePackages:": w.resolvePackageVersions()
        case "jumpToSelection:": w.jumpToSelection()
        case "openInNextEditorPane:": w.openInNextEditorPane()
        case "buildForRunning:", "buildForProfiling:": Task { await w.build(.build) }
        case "buildForTesting:": Task { await w.build(.buildForTesting) }
        case "runWithoutBuilding:": Task { await w.runWithoutBuilding() }
        case "copyBuildFolderPath:": Task { if let f = await w.buildFolder() { ShellPasteboard.copy(f.path) } }
        case "showBuildFolderInFinder:": Task { if let f = await w.buildFolder() { w.navigatorState.revealInFiles(f) } }
        case "deleteDerivedData:": Task { await w.askDeleteDerivedData() }
        case "chooseScheme:": w.showSchemeChooser()
        case "chooseDestination:": w.showDestinationChooser()
        case "showAllRunDestinations:": w.showDestinationChooser(expanded: true)
        case "selectNextScheme:": w.stepScheme(1)
        case "selectPreviousScheme:": w.stepScheme(-1)
        case "showInspector:": w.showInspector(.history)
        case "filterInNavigator:":
            w.isNavigatorShown = true
            w.menuCoverage.filterFocusCount += 1
        case "searchDocumentationForSelection:":
            if let q = w.coverageDocumentationQuery, let u = HelpLinks.documentationSearch(q) { openExternally(u) }
        case "createColumnBreakpoint:": w.createColumnBreakpoint()
        case "createTestFailureBreakpoint:":
            if let f = w.session.testFailureFilter { w.session.breakpoints.exceptionFilters.append(f) }
        case "reloadConsole:": w.perform(.activateConsole)
        default: return false
        }
        return true
    }
}

/// What the coverage layer knows about its actions as a whole.
public enum MenuCoverage {
    /// The actions of `menuCoverageState` that carry a check mark.
    public static let toggles: Set<String> = ["setSyntaxColoring:"]
    /// Items the view layer performs (`ShellMenus.perform`): the window's
    /// full screen, minimise, zoom and raise, the font and colour panels,
    /// Show All. Hide Others is not one: no Linux back end can hide other
    /// applications' windows (`ApplicationWindows.canHideOthers`).
    public static let viewLayerActions: Set<String> = [
        "toggleWorkspaceFullScreen:", "performMiniaturize:", "performZoom:", "arrangeInFront:",
        "orderFrontFontPanel:", "orderFrontColorPanel:", "unhideAllApplications:",
    ]

    /// View ▸ Enter / Exit Full Screen, as AppKit titles it.
    public static func fullScreenTitle(_ isFullScreen: Bool) -> String { isFullScreen ? "Exit Full Screen" : "Enter Full Screen" }
    /// Reads the system clipboard's text (the app sets it; nil: no clipboard).
    @MainActor public static var readClipboard: (() -> String?)?
    /// The clipboard holds text (New File from Clipboard's title and state).
    @MainActor public static var clipboardHasText: Bool { !(readClipboard?() ?? "").isEmpty }
}

extension HelpLinks {
    /// Help ▸ Search Documentation for Selected Text: the documentation
    /// search for a text (as the macOS IDE's `AppCommands.Links`).
    public static func documentationSearch(_ q: String) -> URL? {
        var c = URLComponents(string: "https://developer.apple.com/search/")!
        c.queryItems = [URLQueryItem(name: "q", value: q)]
        return c.url
    }
}

extension WorkspaceShellModel {
    /// The editor's language in the tokenizer's terms (the file's type).
    var coverageLanguage: SourceTokenizer.Language {
        document.map { SourceTokenizer.Language(fileName: ($0.path as NSString).lastPathComponent) } ?? .plain
    }

    /// The project navigator's selected file, group or folder, else the open file.
    var coverageSelectedPath: String? {
        if let id = selection, let item = root.find(id: id), let p = item.path { return p }
        return document?.path
    }

    func coverageSyncEdited() { if let d = openDocuments[document?.path ?? ""] { syncEdited(d) } }

    /// Applies a shared text command's change as one undoable edit.
    @discardableResult
    func applyTextChange(_ c: TextChange?) -> Bool {
        guard let c, let b = editor?.buffer else { return false }
        b.replace(c.range, with: c.replacement, selection: EditorSelection(c.selection))
        coverageSyncEdited()
        return true
    }

    // MARK: Edit

    /// Edit ▸ Copy File and Line (⌃⌥⌘C): "<file name>:<line>".
    var coverageFileAndLine: String? {
        guard let p = document?.path, let b = editor?.buffer else { return nil }
        return "\((p as NSString).lastPathComponent):\(b.caretLine + 1)"
    }

    /// Edit ▸ Copy Symbol Name / Copy Qualified Symbol Name.
    func coverageSymbolName(qualified: Bool) -> String? {
        guard let b = editor?.buffer else { return nil }
        return TextCommands.symbolName(in: b.text, at: b.caret, language: coverageLanguage, qualified: qualified)
    }

    /// Edit ▸ Format ▸ Transformations: the selection, else the word at the
    /// caret, in upper case, lower case or capitalized.
    func transformWords(_ action: String) {
        guard let b = editor?.buffer else { return }
        let ns = b.text as NSString
        var r = NSRange(location: b.selection.range.lowerBound, length: b.selection.range.count)
        if r.length == 0, let w = TextCommands.identifierRange(in: b.text, at: r.location) { r = w }
        guard r.length > 0 else { return }
        let s = ns.substring(with: r)
        let out = action == "uppercaseWord:" ? s.uppercased() : action == "lowercaseWord:" ? s.lowercased() : s.capitalized
        applyTextChange(TextChange(range: r, replacement: out, selection: NSRange(location: r.location, length: (out as NSString).length)))
    }

    // MARK: Editor

    /// Where `swift-format` is (tests stand one in).
    nonisolated(unsafe) static var swiftFormatTool: @Sendable () -> URL? = { SwiftFormatTool.locate() }

    /// Editor ▸ Structure ▸ Format File / Format Selection with
    /// `swift-format`: run off the main thread, applied if the text has
    /// not changed meanwhile.
    @discardableResult
    public func formatWithSwiftFormat(selectionOnly: Bool) async -> Bool {
        // The editor asked (another file may be focused when the tool returns).
        guard let d = editor, let path = document?.path else { return false }
        let b = d.buffer
        let text = b.text
        var lines: ClosedRange<Int>?
        if selectionOnly {
            let a = b.document.line(containing: b.selection.range.lowerBound) + 1
            let z = b.document.line(containing: max(b.selection.range.lowerBound, b.selection.range.upperBound - (b.selection.range.isEmpty ? 0 : 1))) + 1
            lines = a...z
        }
        let tool = Self.swiftFormatTool
        let result = await Task.detached { SwiftFormatTool.format(text, fileName: path, lines: lines, tool: tool()) }.value
        // A document closed meanwhile keeps its file as it was.
        guard case .success(let formatted) = result, openDocuments[d.path] === d, b.text == text, formatted != text else {
            if case .failure = result { noteLanguage("swift-format is not available") }
            return false
        }
        // Into the document that was formatted, whichever is focused now.
        let len = (text as NSString).length
        b.replace(NSRange(location: 0, length: len), with: formatted,
                  selection: EditorSelection(caret: min(b.caret, (formatted as NSString).length)))
        syncEdited(d)
        return true
    }

    // MARK: Editor ▸ Syntax Coloring

    /// The language a Syntax Coloring item's tag names (`EditorMenu.syntaxTag`);
    /// nil for Default for File Type.
    static func syntaxColoring(tag: Int) -> SourceTokenizer.Language? {
        let all = SourceTokenizer.Language.allCases
        return tag != EditorMenu.defaultSyntaxTag && all.indices.contains(tag) ? all[tag] : nil
    }

    // MARK: Find, File, Navigate

    /// Find ▸ Find in Selected File… / Groups…: the Find navigator scoped to
    /// the project navigator's selection.
    public func findInSelectedGroups() {
        guard let p = coverageSelectedPath else { return }
        showFindInWorkspace()
        setFindScope(.group(p))
    }

    /// File ▸ New ▸ New File from Clipboard: "File" (then "File 2", …) at
    /// the navigator's insertion point, holding the clipboard's text, opened
    /// (the macOS IDE's `newFileFromClipboard`).
    public func newFileFromClipboard() {
        guard let text = MenuCoverage.readClipboard?(), !text.isEmpty, newEmptyNavigatorFile() != nil, let d = editor else { return }
        guard (try? text.write(toFile: d.path, atomically: true, encoding: .utf8)) != nil else { return }
        _ = d.reloadFromDisk()
    }

    /// File ▸ Packages ▸ Resolve Package Versions: `swift package resolve`
    /// in the package's folder, its output in the console.
    public func resolvePackageVersions() {
        let dir = session.model.url.hasDirectoryPath ? session.model.url : session.model.url.deletingLastPathComponent()
        Task.detached { [weak self] in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            p.arguments = ["swift", "package", "resolve"]
            p.currentDirectoryURL = dir
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            try? p.run()
            let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            p.waitUntilExit()
            let status = p.terminationStatus
            await MainActor.run {
                self?.session.appendConsole(out + "Ycode: resolve package versions \(status == 0 ? "finished" : "failed")\n", kind: .debugger)
            }
        }
    }

    /// Navigate ▸ Jump to Selection (⌥⌘L): the editor scrolls to its
    /// selection (which stays as it is).
    public func jumpToSelection() {
        guard let b = editor?.buffer, let path = document?.path else { return }
        let keep = b.selection
        open(path, line: b.caretLine + 1)
        b.setSelection(keep)
    }

    /// Navigate ▸ Open in Next Editor Pane: the selected file (else the open
    /// one) in the pane after the focused one, made when there is one pane.
    public func openInNextEditorPane() {
        guard let path = coverageSelectedPath ?? document?.path else { return }
        let p = panes
        if p.panes.count == 1 {
            splitEditor(sideBySide: true)
        } else {
            focusPane(p.panes[(p.focused + 1) % p.panes.count].id)
        }
        open(path)
    }

    // MARK: Product

    /// The build products folder of the scheme (swift-build's layout), as
    /// the macOS IDE finds it.
    public func buildFolder() async -> URL? {
        let request = session.model.buildRequest(scheme: session.scheme, destination: session.destination, action: .build)
        let engine = session.engine
        guard let exe = await Task.detached(operation: { engine.executablePath(for: request) }).value,
              let r = exe.range(of: "/Products/") else { return nil }
        return URL(fileURLWithPath: String(exe[..<r.lowerBound]))
    }

    /// Product ▸ Perform Action ▸ Run Without Building: the last build's
    /// product runs.
    public func runWithoutBuilding() async {
        isDebugAreaShown = true
        let request = session.model.buildRequest(scheme: session.scheme, destination: session.destination, action: .build)
        let engine = session.engine
        let program = await Task.detached { engine.executablePath(for: request) }.value
        await session.run(program: program)
    }

    /// Product ▸ Delete Derived Data…: asks first (`answerDeleteDerivedData`).
    public func askDeleteDerivedData() async {
        guard let build = await buildFolder() else { return }
        let folder = IDEToolActions.derivedDataFolder(buildFolder: build)
        isNavigatorShown = true
        menuCoverage.deleteDerivedData = (folder, "Delete the derived data of \u{201C}\(session.model.displayName)\u{201D}?",
                                          "\(folder.path) and everything in it is deleted: build products, intermediate files and indexes. "
                                              + "The next build builds everything again.")
    }

    /// The Delete Derived Data question answered ("Delete" deletes).
    @discardableResult
    public func answerDeleteDerivedData(delete: Bool) -> Bool {
        guard let q = menuCoverage.deleteDerivedData else { return false }
        menuCoverage.deleteDerivedData = nil
        guard delete else { return false }
        let ok = IDEToolActions.deleteDerivedData(q.folder)
        if ok { session.appendConsole("Ycode: deleted the derived data at \(q.folder.path)\n", kind: .debugger) }
        return ok
    }

    /// Product ▸ Scheme ▸ Select Next / Previous Scheme, wrapping.
    public func stepScheme(_ d: Int) {
        guard !schemes.isEmpty else { return }
        let i = schemes.firstIndex(of: scheme ?? "") ?? 0
        scheme = schemes[(i + d + schemes.count) % schemes.count]
    }

    // MARK: Help, Debug

    /// The selected text, else the word at the caret.
    var coverageDocumentationQuery: String? {
        guard let b = editor?.buffer else { return nil }
        if !b.selection.isEmpty { return b.selectedText.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let r = TextCommands.identifierRange(in: b.text, at: b.caret) else { return nil }
        return (b.text as NSString).substring(with: r)
    }

    /// Debug ▸ Breakpoints ▸ Create Column Breakpoint: at the caret's line and column.
    public func createColumnBreakpoint() {
        guard let p = document?.path, let b = editor?.buffer else { return }
        session.breakpoints.addColumn(file: p, line: b.caretLine + 1, column: b.caretColumn + 1)
    }
}
