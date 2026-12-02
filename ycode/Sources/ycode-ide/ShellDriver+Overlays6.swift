import Foundation
import SwiftUI
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell

// YCODE_IDE_OVERLAYS6=<prefix>: beta 6's editor overlays (B6-OVERLAYS),
// with a project open (a Swift file with a type, a comment and a string
// naming it):
//
//   1. the find bar sliding in (⌘F), open with a query, the replace row,
//      sliding away (P-079)
//   2. the completion list after "c." (P-081), with the server
//   3. Quick Help with Relationships (P-082); a module's help in the
//      Quick Help inspector (beta 5 leftover)
//   4. Open Quickly with an SDK result and an alternate (P-087)
//   5. the rename mode with its scopes (P-085)
//
// Each state writes <prefix>-<state>.png; each step prints "overlays6 <state>: …".
extension ShellDriver {
    #if os(Linux)
    static func overlays6Walk(_ app: ShellAppModel, prefix: String) async {
        guard let w = app.workspace else {
            say("overlays6: run with a project path")
            return
        }
        func shot(_ state: String, settle: Double = 0.4) async {
            await pause(settle)
            say("overlays6 \(state): " + OpenViewsAutomation.screenshot(to: "\(prefix)-\(state).png"))
        }
        let files = w.session.model.root.allFiles.filter { $0.name.hasSuffix(".swift") && $0.name != "Package.swift" }
        guard let path = files.first(where: { (try? String(contentsOfFile: $0.path ?? "", encoding: .utf8))?.contains("struct ") == true })?.path
            ?? files.first?.path else {
            say("overlays6: no Swift file")
            return
        }
        w.open(path)
        await pause(0.6)
        if let e = frame("editor") { await OpenViewsAutomation.click(at: CGPoint(x: e.midX, y: e.minY + 40)) }
        await pause(0.3)

        // 1. The find bar.
        w.perform(.find)
        await shot("findbar-sliding", settle: 0.17)
        await shot("findbar-open", settle: 0.4)
        w.findBar.query = "radius"
        w.findBar.refresh()
        say("overlays6 findbar: count \(w.findBar.countText) frame \(frame("find bar").map { "\($0)" } ?? "none")")
        await shot("findbar-query")
        w.findBar.showsReplace = true
        await shot("findbar-replace", settle: 0.4)
        w.findBar.isShown = false
        await shot("findbar-closing", settle: 0.16)
        await shot("findbar-closed", settle: 0.5)

        // 2. Completion after "c." (the server's list, in name order).
        for _ in 0..<160 where w.session.language == nil { await pause(0.25) }
        say("overlays6: server \(w.session.language == nil ? "missing" : "started")")
        if let b = w.editor?.buffer, case let r = (b.text as NSString).range(of: "print(c.area").location, r != NSNotFound {
            // After "c." of "print(c.area": wait until the server answers there.
            b.setCaret(r + 8)
            for _ in 0..<60 { if !(await w.completions()).isEmpty { break }; await pause(1) }
            b.replace(NSRange(location: r + 8, length: 4), with: "")
            b.setCaret(r + 8)
            // ⌃Space after "c.": the whole list, in name order.
            OpenViewsAutomation.press(.space, modifiers: [.control])
            for _ in 0..<40 { await pause(0.25) }
            await shot("completion")
            let items = await w.completions()
            say("overlays6 completion: \(items.prefix(8).map { "\($0.label) kind \($0.kind ?? -1)" })")
            OpenViewsAutomation.press(.escape)
            b.undo()
            await pause(0.3)
        }

        // 3. Quick Help with Relationships, then a module in the inspector.
        if let d = w.editor {
            var doc = QuickHelpDocument(hover: "```swift\nstruct Circle\n```\nA circle.", file: d.path)
            if doc.conformances.isEmpty { doc.conformances = ["Equatable"] }
            // A use low in the file, so the popover above it stays in the window.
            let at = (d.buffer.text as NSString).range(of: "Circle(radius: 2", options: .backwards).location
            w.showQuickHelpPopover(doc, at: at == NSNotFound ? 0 : at, text: "Circle")
            say("overlays6 quickhelp: title \(doc.displayTitle) conformances \(doc.conformances) sections \(doc.sectionOrder)")
            await shot("quickhelp-relationships")
            w.dismissQuickHelp()
            // Near the top: kept inside the window (PopoverFit), below when there is no room above.
            let top = (d.buffer.text as NSString).range(of: "struct Circle").location
            w.showQuickHelpPopover(doc, at: top == NSNotFound ? 0 : top + 7, text: "Circle")
            await shot("quickhelp-near-top")
            w.dismissQuickHelp()
            w.perform(.showQuickHelpInspector)
            d.buffer.setSelection(EditorSelection(caret: 9))
            w.refreshQuickHelpInspector()
            await w.quickHelpInspectorSettled()
            say("overlays6 inspector: \(w.languageFeatures.inspectorHelp.map { "\($0.title) module \($0.isModule)" } ?? "none")")
            await shot("quickhelp-inspector-module")
        }

        // 4. Open Quickly: the SDK (read in the background) and an alternate.
        w.showOpenQuickly()
        await pause(0.4)
        OpenViewsAutomation.type("Circle")
        await pause(0.6)
        say("overlays6 openquickly: " + w.openQuickly.rows.prefix(6).map { "\($0.candidate.title) \($0.alternatesText ?? "")" }.joined(separator: " | "))
        await shot("openquickly-alternates")
        for _ in 0..<80 where OpenQuicklySDK.Index.shared.cached == nil { await pause(0.25) }
        // A Foundation type when the toolchain has its interface, else a header.
        let sdk = OpenQuicklySDK.Index.shared.cached ?? []
        w.openQuickly.query = sdk.contains { $0.title == "JSONDecoder" } ? "JSONDecoder" : "stdio.h"
        await pause(0.4)
        say("overlays6 openquickly-sdk: \(OpenQuicklySDK.Index.shared.cached?.count ?? 0) SDK candidates; "
            + w.openQuickly.rows.prefix(6).map { "\($0.candidate.title) [\($0.candidate.groupPath.joined(separator: " › "))]" }.joined(separator: " | "))
        await shot("openquickly-sdk")
        OpenViewsAutomation.press(.escape)
        await pause(0.3)

        // 5. The rename mode (the occurrences from the text here; the server's in use).
        if let d = w.editor {
            let text = d.buffer.text
            let code = [d.path: RenameMode.wordRanges(of: "Circle", in: text).filter { r in
                let line = (text as NSString).substring(with: (text as NSString).lineRange(for: r))
                return !line.contains("//") && !line.contains("\"Circle\"")
            }]
            w.languageFeatures.renameMode = RenameMode(oldName: "Circle", code: code, files: RenameMode.workspaceTexts(root: w.session.model.root, override: [d.path: text]))
            await pause(0.2)
            OpenViewsAutomation.type("Disc")
            w.languageFeatures.renameMode?.newName = "Disc"
            await shot("rename-mode")
            w.languageFeatures.renameMode?.toggleAll()
            say("overlays6 rename: \(w.languageFeatures.renameMode.map { "\($0.allTitle) " + RenameMode.Scope.allCases.map($0.title).joined(separator: ", ") } ?? "none")")
            await shot("rename-mode-all")
            w.cancelRenameMode()
            await shot("rename-cancelled")
        }
    }
    #endif
}
