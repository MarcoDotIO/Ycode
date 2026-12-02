import Foundation
import SwiftUI
import YcodeIDECore
import YcodeIDEShell

/// The Linux panes' part of restoring the workspace window on reopen
/// (`workspace-window.md` W7.1, council row 186): each pane's editor tells
/// the model its first visible line when the workspace is saved, and a
/// restored pane scrolls its saved first line to the top once it has been
/// measured and drawn, as the macOS IDE's panes do.
extension SourceEditorController {
    /// The first logical line whose row shows at the top (1-based): a row
    /// more than half scrolled past counts as gone.
    var firstVisibleLine: Int {
        guard measured, lineHeight > 0 else { return 1 }
        let y = max(0, top - Self.topInset)
        var row = Int((y / lineHeight).rounded(.down))
        if y - CGFloat(row) * lineHeight > lineHeight / 2 { row += 1 }
        guard row < visualRowCount else { return buffer.lineCount }
        return line(atRow: row) + 1
    }

    /// Scrolls so that `line` (1-based) starts at the top (line 1: the
    /// document's top).
    func scroll(toTopLine line: Int) {
        let n = min(max(1, line), max(1, buffer.lineCount))
        scroll(x: left, y: n <= 1 ? 0 : lineTop(n - 1))
    }
}

/// Restored panes waiting for their first measured frame.
@MainActor
enum PaneRestore {
    private static var pending: [ObjectIdentifier: Int] = [:]

    /// The pane's editor appeared: wires the model's question and takes
    /// the pane's saved first line, if any.
    static func paneAppeared(model: WorkspaceShellModel, pane: Int, controller c: SourceEditorController) {
        if model.restore.firstVisibleLine == nil {
            model.restore.firstVisibleLine = { pane, path in PaneControllers.existing(pane: pane, path: path)?.firstVisibleLine }
        }
        if let line = model.restore.takeTopLine(pane: pane, path: c.document.path) { pending[ObjectIdentifier(c)] = line }
    }

    /// Placed panes watched for `guardSeconds` (council round 8, row 202):
    /// one put back at its document's top meanwhile (a later layout or
    /// re-wrap) scrolls to its saved line again, as on macOS.
    private static var guarded: [ObjectIdentifier: (line: Int, until: Date)] = [:]
    static let guardSeconds: TimeInterval = 4

    /// Called after each frame of an editor: the saved line once it can be placed.
    static func frameDrawn(_ c: SourceEditorController) {
        let id = ObjectIdentifier(c)
        if let g = guarded[id] {
            if Date() >= g.until {
                guarded[id] = nil
            } else if c.measured, c.firstVisibleLine == 1 {
                DispatchQueue.main.async { c.scroll(toTopLine: g.line) }
            }
        }
        guard !pending.isEmpty, c.measured, let line = pending[id] else { return }
        pending[id] = nil
        if line > 1 { guarded[id] = (line, Date().addingTimeInterval(guardSeconds)) }
        DispatchQueue.main.async { c.scroll(toTopLine: line) }
    }
}

#if os(Linux)
/// The workspace window's frame on reopen (P-034, L-023): the model asks
/// for the frame when it saves the layout, and a saved frame is put back
/// once the window is up (OpenViews' `WindowControls`; on Wayland only the
/// size: no client places its windows there).
struct WindowFrameRestore: ViewModifier {
    var model: WorkspaceShellModel
    @Environment(\.windowControls) private var controls

    func body(content: Content) -> some View {
        content.onAppear {
            let c = controls
            model.restore.windowFrame = {
                guard let f = c?.frame else { return nil }
                return WorkspaceUserState.WindowFrame(x: f.origin.map { Double($0.x) }, y: f.origin.map { Double($0.y) },
                                                      width: Double(f.size.width), height: Double(f.size.height))
            }
            guard let f = model.restore.pendingWindowFrame, f.width > 100, f.height > 100 else { return }
            model.restore.pendingWindowFrame = nil
            let origin = f.x.flatMap { x in f.y.map { CGPoint(x: x, y: $0) } }
            c?.setFrame(origin: origin, size: CGSize(width: f.width, height: f.height))
        }
    }
}
#else
struct WindowFrameRestore: ViewModifier {
    var model: WorkspaceShellModel
    func body(content: Content) -> some View { content }
}
#endif
