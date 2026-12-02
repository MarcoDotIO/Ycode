import Foundation
import YcodeIDECore
import YcodeLanguage

/// Refactor ▸ Rename… as a mode over the editor (P-085, `RenameMode`; the
/// macOS IDE's `RenameModeView`): the server's occurrences and the name in
/// comments, strings and other files, as excerpts under the scope toggles;
/// Rename applies the included ones, Cancel leaves everything as it was.
extension WorkspaceShellModel {
    /// Opens the mode for the symbol at the caret. False when it cannot be
    /// renamed.
    @discardableResult
    public func beginRenameMode() async -> Bool {
        guard let t = languageTarget(), !t.document.buffer.isReadOnly else { return false }
        dismissQuickHelp()
        let session = session
        guard let r = await withLanguageTimeout(nil, { await session.prepareRename(t.url, at: t.position) }) else {
            noteLanguage("Can't rename this symbol")
            return false
        }
        let d = t.document
        let a = offset(of: r.start, in: d), b = offset(of: r.end, in: d)
        // Fix round bug 4: a function's placeholder is its compound name;
        // its occurrences spell the base name.
        let (name, compound) = RenameMode.names(placeholder: r.placeholder, rangeText: b > a ? d.buffer.string(a..<b) : "")
        var open: [String: String] = [:]
        for (path, doc) in openDocuments { open[path] = doc.buffer.text }
        let root = session.model.root
        let opened = open
        let texts = await Task.detached { RenameMode.workspaceTexts(root: root, override: opened) }.value
        var code: [String: [NSRange]] = [:]
        if let same = await withLanguageTimeout(nil, { await session.rename(t.url, at: t.position, to: compound) }) {
            code = RenameMode.codeRanges(same, texts: texts, baseName: name)
        }
        if code.isEmpty {
            let refs = await withLanguageTimeout([], { await session.references(t.url, at: t.position) })
            code = RenameMode.codeRanges(refs, texts: texts, baseName: name)
        }
        if code.isEmpty, let text = open[d.path] {
            // The server has nothing yet (still indexing): the name's code occurrences in this file.
            code[d.path] = RenameMode.codeWordRanges(of: name, in: text, fileName: (d.path as NSString).lastPathComponent)
        }
        var mode = RenameMode(oldName: name, code: code, files: texts)
        mode.compoundName = compound
        // A project's file references are not rewritten: only a package's files are renamed.
        if session.model.kind != .package { mode.occurrences.removeAll { $0.scope == .fileNames } }
        mode.symbolPath = d.path
        mode.symbolPosition = t.position
        mode.symbolOffset = a
        // Not `rename`: that is the in-place box's (P-084), which the mode replaces.
        languageFeatures.renameMode = mode
        openRenameEditorTab(path: d.path)   // its own tab, for the document it was built for (spec §5; review S4)
        return true
    }

    /// The mode's Cancel (Escape).
    public func cancelRenameMode() {
        languageFeatures.renameMode = nil
        closeRenameEditorTab()   // B6-TABS
        cancelRename()
    }

    /// The mode's Rename: code through the server (when included), the
    /// included textual occurrences as text, one edit per file; a
    /// package's file named after the symbol is renamed. Returns the paths changed.
    @discardableResult
    public func applyRenameMode() async -> [String] {
        let f = languageFeatures
        guard let mode = f.renameMode, mode.canRename else { return [] }
        f.renameMode = nil
        closeRenameEditorTab()   // B6-TABS
        var changes: [URL: [TextEdit]] = [:]
        if mode.included.contains(.code), let path = mode.symbolPath, let position = mode.symbolPosition {
            let session = session
            if let edit = await withLanguageTimeout(nil, { await session.rename(URL(fileURLWithPath: path), at: position, to: RenameMode.serverName(mode.newName, compound: mode.compoundName ?? mode.oldName)) }) {
                for (u, e) in edit.changes where mode.includesFile(u) { changes[u.standardizedFileURL, default: []] += e }
            }
        }
        for (path, edits) in mode.textEdits {
            guard let text = mode.texts[path] else { continue }
            let index = LineIndex(text)
            changes[URL(fileURLWithPath: path).standardizedFileURL, default: []] += edits.map {
                TextEdit(start: index.position(at: $0.range.location), end: index.position(at: NSMaxRange($0.range)), newText: $0.newText)
            }
        }
        let changed = applyWorkspaceEdit(WorkspaceEdit(changes: changes))
        if session.model.kind == .package, !mode.fileRenames.isEmpty {
            var moved: [String: String] = [:]
            for r in mode.fileRenames where (try? FileManager.default.moveItem(atPath: r.from, toPath: r.to)) != nil { moved[r.from] = r.to }
            rebuildNavigatorTree()
            followMovedFiles(moved)
        }
        cancelRename()
        return changed
    }
}
