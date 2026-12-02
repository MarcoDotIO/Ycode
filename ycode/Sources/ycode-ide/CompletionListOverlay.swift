import Foundation
import SwiftUI
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell
import YcodeSyntax

/// The completion list on Linux (P-081, `CompletionListLayout`, as the
/// macOS `CompletionPopupView`): 247 points wide on the list's fill,
/// 22-point rows with a filled kind tile, the name with its argument labels
/// dimmed, a subtle grey selection; under the rows the detail pane with the
/// selected item's syntax-coloured declaration and its summary.
extension SourceEditorController {
    /// The list's frame in the editor (nil when hidden): the whole panel,
    /// the rows' part, the first row shown and the row height. Under the
    /// word, the names lined up with it; above the line when there is no
    /// room below.
    func completionListFrame(in size: CGSize) -> (panel: CGRect, list: CGRect, first: Int, rowHeight: CGFloat)? {
        guard let c = completion else { return nil }
        let L = CompletionListLayout.self
        let rows = min(L.maxRows, c.shown.count)
        let width = min(CGFloat(L.width), max(120, size.width - 8))
        let listH = CGFloat(L.listHeight(rows: rows))
        let selected = c.shown.indices.contains(c.selected) ? c.shown[c.selected] : nil
        let detailH = selected.flatMap { L.showsDetail(documentation: $0.documentation) ? CGFloat(L.detailHeight(summaryLines: Self.summaryLines($0, width: width))) : nil } ?? 0
        let h = listH + detailH
        let n = buffer.document.line(containing: c.wordStart)
        let p = position(ofOffset: c.wordStart, line: n)
        let x = textOrigin + p.x - left - CGFloat(L.labelInset)
        let rowTop = lineTop(n) + CGFloat(p.row) * lineHeight - top
        // Fix round bug 8: inside the editor, above the line without room below.
        let area = CGRect(x: gutterWidth, y: 0, width: max(width, size.width - gutterWidth - 4), height: size.height)
        let panel = L.place(lineTop: Double(rowTop), lineBottom: Double(rowTop + lineHeight), x: Double(x),
                            size: CGSize(width: width, height: h), area: area).frame
        let first = max(0, min(c.selected - rows / 2, c.shown.count - rows))
        return (panel, CGRect(x: panel.minX, y: panel.minY, width: width, height: listH), first, CGFloat(L.rowHeight))
    }

    /// Wrapped lines of an item's summary (an estimate: the toolkit's
    /// proportional face averages ≈ 0.52 em per character).
    static func summaryLines(_ item: EditorCompletion, width: CGFloat) -> Int {
        guard let s = CompletionListLayout.summary(item.documentation) else { return 0 }
        let L = CompletionListLayout.self
        let perLine = max(10, Int((width - 2 * CGFloat(L.detailPadding)) / CGFloat(L.detailSummaryFontSize * 0.52)))
        return max(1, (s.count + perLine - 1) / perLine)
    }
}

extension SourceEditorPainter {
    /// Draws the completion list and its detail pane.
    func drawCompletionList(_ ctx: inout GraphicsContext, size: CGSize) {
        let c = controller
        guard let list = c.completion, let f = c.completionListFrame(in: size) else { return }
        let L = CompletionListLayout.self
        let dark = colors.dark
        let panel = Path(roundedRect: f.panel, cornerRadius: CGFloat(L.cornerRadius), style: .continuous)
        var shadow = ctx
        shadow.addFilter(.shadow(color: .black.opacity(0.3), radius: 8, x: 0, y: 3))
        shadow.fill(panel, with: .color(Color(popoverHex: L.fill(dark: dark))))
        let label = colors.label, dimmed = colors.secondaryLabel
        let rows = min(L.maxRows, list.shown.count)
        for r in 0..<rows {
            let i = f.first + r
            guard list.shown.indices.contains(i) else { break }
            let row = CGRect(x: f.list.minX, y: f.list.minY + CGFloat(L.padding) + CGFloat(r) * f.rowHeight, width: f.list.width, height: f.rowHeight)
            if i == list.selected {
                ctx.fill(Path(roundedRect: row.insetBy(dx: CGFloat(L.selectionInset), dy: 0), cornerRadius: CGFloat(L.selectionRadius), style: .continuous),
                         with: .color(Color(popoverHex: L.selection(dark: dark))))
            }
            let item = list.shown[i]
            drawTile(&ctx, L.tile(kind: item.kind), at: CGPoint(x: row.minX + CGFloat(L.tileInset), y: row.midY - CGFloat(L.tileSize) / 2))
            let parts = L.labelParts(item.label)
            let text = Text(verbatim: parts.base).foregroundStyle(label) + Text(verbatim: parts.dimmed).foregroundStyle(dimmed)
            ctx.draw(text.font(.system(size: CGFloat(L.labelFontSize))),
                     at: CGPoint(x: row.minX + CGFloat(L.labelInset), y: row.midY), anchor: .leading)
        }
        guard list.shown.indices.contains(list.selected), L.showsDetail(documentation: list.shown[list.selected].documentation) else { return }
        let item = list.shown[list.selected]
        let top = f.list.maxY
        // §6: the pane's own fill (#2C2C2C in dark).
        ctx.fill(Path(roundedRect: CGRect(x: f.panel.minX, y: top, width: f.panel.width, height: f.panel.maxY - top), cornerRadius: CGFloat(L.cornerRadius),
                      style: .continuous), with: .color(Color(popoverHex: L.detailFill(dark: dark))))
        ctx.fill(Path(CGRect(x: f.panel.minX, y: top, width: f.panel.width, height: CGFloat(L.cornerRadius))), with: .color(Color(popoverHex: L.detailFill(dark: dark))))
        ctx.fill(Path(CGRect(x: f.panel.minX, y: top, width: f.panel.width, height: 1)), with: .color(Color(popoverHex: L.divider(dark: dark))))
        let pad = CGFloat(L.detailPadding)
        let decl = L.declaration(label: item.label, detail: item.detail, kind: item.kind)
        let runs = (MergeSheetLayout.highlight([decl], fileName: "Declaration.swift").first ?? []).map { EditorRun($0.text, role: $0.role) }
        ctx.draw(self.text(runs).font(.system(size: CGFloat(L.detailDeclarationFontSize), design: .monospaced)),
                 at: CGPoint(x: f.panel.minX + pad, y: top + pad + CGFloat(L.detailDeclarationLineHeight) / 2), anchor: .leading)
        if let s = L.summary(item.documentation) {
            let lines = min(SourceEditorController.summaryLines(item, width: f.panel.width), L.detailSummaryMaxLines)
            let box = CGRect(x: f.panel.minX + pad, y: top + pad + CGFloat(L.detailDeclarationLineHeight + L.detailSpacing),
                             width: f.panel.width - 2 * pad, height: CGFloat(lines) * CGFloat(L.detailLineHeight))
            ctx.draw(Text(verbatim: s).font(.system(size: CGFloat(L.detailSummaryFontSize))).foregroundStyle(dimmed), in: box)
        }
    }

    private func drawTile(_ ctx: inout GraphicsContext, _ t: CompletionListLayout.Tile, at p: CGPoint) {
        let L = CompletionListLayout.self
        let r = CGRect(x: p.x, y: p.y, width: CGFloat(L.tileSize), height: CGFloat(L.tileSize))
        guard let letter = t.letter else {
            ctx.fill(Path(ellipseIn: CGRect(x: r.midX - 3.5, y: r.midY - 3.5, width: 7, height: 7)), with: .color(Color(popoverHex: t.fill)))
            return
        }
        ctx.fill(Path(roundedRect: r, cornerRadius: CGFloat(L.tileRadius), style: .continuous), with: .color(Color(popoverHex: t.fill)))
        ctx.draw(Text(verbatim: letter).font(.system(size: CGFloat(L.tileFontSize), weight: .bold)).foregroundStyle(Color.white),
                 at: CGPoint(x: r.midX, y: r.midY), anchor: .center)
    }
}

/// The list in the accessibility tree (P-206): a dialog named
/// "Completions" with one button per shown item; pressing one accepts it.
/// The rows are drawn by the editor's canvas; these are their invisible
/// stand-ins over them.
struct CompletionListAccessibility: View {
    let controller: SourceEditorController

    var body: some View {
        let c = controller
        let _ = c.redraw.tick   // follows the list as the canvas does
        let size = c.viewport
        if let list = c.completion, let f = c.completionListFrame(in: size) {
            let rows = min(CompletionListLayout.maxRows, list.shown.count)
            ZStack(alignment: .topLeading) {
                ForEach(0..<rows, id: \.self) { r in
                    let i = f.first + r
                    if list.shown.indices.contains(i) {
                        let item = list.shown[i]
                        Color.clear
                            .frame(width: f.list.width, height: f.rowHeight)
                            .offset(x: f.list.minX, y: f.list.minY + CGFloat(CompletionListLayout.padding) + CGFloat(r) * f.rowHeight)
                            .accessibilityElement()
                            .accessibilityLabel(CompletionListLayout.accessibilityLabel(label: item.label, kind: item.kind))
                            .accessibilityAddTraits(i == list.selected ? [.isButton, .isSelected] : .isButton)
                            .accessibilityAction { c.acceptCompletion(i) }
                    }
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(CompletionListLayout.accessibilityTitle)
            .accessibilityAddTraits(.isModal)
        }
    }
}

/// What lies over the editor's text: the completion list's accessibility
/// stand-ins (P-206) and, in the focused pane, Refactor ▸ Rename…'s mode
/// (P-085, `RenameModeOverlay`).
struct EditorOverlayLayer: View {
    let controller: SourceEditorController
    var model: WorkspaceShellModel
    var isFocusedPane: Bool

    var body: some View {
        ZStack {
            CompletionListAccessibility(controller: controller)
            if isFocusedPane, model.languageFeatures.renameMode != nil {
                RenameModeOverlay(model: model)
            }
        }
    }
}
