import Foundation
import SwiftUI
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell

// The Linux painter's folding, annotation and MARK drawing (beta 6,
// B6-TEXT), as the macOS editor draws them:
//
// - P-057: a folded line `{ ••• }` (the capsule inside the braces, then the
//   closing brace and the rest of its line);
// - P-058: the fold motion, drawn as moving pieces of the open layout;
// - P-060: the ribbon's marks and hover;
// - P-072: issue tints from the number column, the message band with its
//   icon tile, straight and dotted underlines;
// - P-055: the MARK rule from the number column.
extension SourceEditorPainter {
    func hex(_ v: UInt32, _ opacity: Double = 1) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: opacity)
    }

    private func top(_ n: Int) -> CGFloat { controller.lineTop(n) - controller.top }

    // MARK: P-055

    /// The MARK separators (Settings ▸ Editing ▸ MARK separators, L-140): a
    /// rule above each `// MARK: -` line, from the number column on.
    func drawMarkRules(_ ctx: inout GraphicsContext, lines: [Int], width: CGFloat) {
        guard Preferences.shared.showMarkSeparators else { return }
        let marks = EditorMarkLines.lines(controller)
        guard !marks.isEmpty else { return }
        let x = CGFloat(EditorAnnotationLook.markRuleStart)
        for n in lines where marks.contains(n + 1) {
            ctx.fill(Path(CGRect(x: x, y: top(n), width: width - x, height: 1)), with: .color(colors.separator))
        }
    }

    /// The tints and rules' parts in the gutter (drawn after its background).
    func drawGutterTints(_ ctx: inout GraphicsContext, lines: [Int]) {
        let c = controller
        let x = CGFloat(EditorAnnotationLook.tintStart)
        let marks = Preferences.shared.showMarkSeparators ? EditorMarkLines.lines(c) : []
        for n in lines {
            if let i = issues[n + 1] {
                ctx.fill(Path(CGRect(x: x, y: top(n), width: c.gutterWidth - x, height: c.lineHeight)),
                         with: .color(hex(EditorAnnotationLook.tint(error: i.isError, dark: colors.dark))))
            }
            if marks.contains(n + 1) {
                let r = CGFloat(EditorAnnotationLook.markRuleStart)
                ctx.fill(Path(CGRect(x: r, y: top(n), width: c.gutterWidth - r, height: 1)), with: .color(colors.separator))
            }
        }
    }

    // MARK: P-057

    /// A folded line's runs: up to and with its opening brace.
    func foldedRuns(_ n: Int, _ runs: [EditorRun]) -> [EditorRun] {
        let c = controller
        guard let f = c.folds.foldedLines[n + 1] else { return runs }
        let b = c.buffer
        let col = c.layout.displayColumn(ofOffset: b.document.lineStart(n) + f.headEnd, line: n, in: b)
        return EditorDisplayLine(runs: runs).split(atColumn: col).0
    }

    /// The tokens, the closing braces after them and the braces' flash.
    func drawFoldTokens(_ ctx: inout GraphicsContext, lines: [Int], textX: CGFloat) {
        let c = controller
        let folds = c.folds
        let flash = c.foldFlash
        let flashFill = hex(FoldMotion.braceFlashFill, FoldMotion.braceFlashOpacity * flash)
        let b = c.buffer
        let lh = c.lineHeight
        guard !folds.foldedLines.isEmpty || flash > 0 else { return }
        for n in lines {
            guard let f = folds.foldedLines[n + 1] else { continue }
            let p = c.position(ofOffset: b.document.lineStart(n) + f.headEnd, line: n)
            let y = top(n) + CGFloat(p.row) * lh
            let box = EditorFolding.tokenBox(x: Double(textX + p.x), lineHeight: Double(lh))
            let rect = CGRect(x: box.x, y: Double(y) + box.y, width: box.width, height: box.height)
            ctx.fill(Path(roundedRect: rect, cornerRadius: rect.height / 2), with: .color(hex(EditorFolding.tokenFill(dark: colors.dark))))
            let dot = CGFloat(EditorFolding.tokenDotDiameter)
            for d in EditorFolding.dotCentres(box: (Double(rect.minX), Double(rect.minY), Double(rect.width), Double(rect.height))) {
                ctx.fill(Path(ellipseIn: CGRect(x: d.x - dot / 2, y: d.y - dot / 2, width: dot, height: dot)),
                         with: .color(hex(EditorFolding.tokenDots(dark: colors.dark))))
            }
            guard !f.tail.isEmpty else { continue }
            let e = f.endLine - 1
            let line = c.layout.displayLine(e, in: b)
            let col = c.layout.displayColumn(ofOffset: b.document.lineStart(e) + f.tailStart, line: e, in: b)
            let tail = line.split(atColumn: col - line.firstColumn).1
            let tx = CGFloat(EditorFolding.tailX(tokenStart: Double(textX + p.x)))
            if flash > 0, c.folds.motion?.flashTails.contains(n + 1) == true {
                ctx.fill(Path(roundedRect: CGRect(x: tx - 1, y: y + 1, width: c.layout.advance + 2, height: lh - 2), cornerRadius: 2), with: .color(flashFill))
            }
            if !tail.isEmpty { drawRuns(&ctx, tail, at: tx, y: y + c.textDrop, font: font(c)) }
        }
        guard flash > 0, let m = folds.motion else { return }
        for o in m.flashOffsets where o < b.length {
            let n = b.document.line(containing: o)
            guard !c.isFolded(n) else { continue }
            let p = c.position(ofOffset: o, line: n)
            ctx.fill(Path(roundedRect: CGRect(x: textX + p.x - 1, y: top(n) + CGFloat(p.row) * lh + 1, width: c.layout.advance + 2, height: lh - 2),
                          cornerRadius: 2), with: .color(flashFill))
        }
    }

    // MARK: P-060

    /// The ribbon (`editor-depth-observed.md` §2): a 6-point strip, each
    /// line in its innermost region's level grey; the hovered region's
    /// lines a capsule about 11 wide, #222222 with lighter sides and ends.
    func drawRibbon(_ ctx: inout GraphicsContext, lines: [Int]) {
        guard Preferences.shared.showFoldingRibbon else { return }
        let c = controller
        let folds = c.folds
        folds.refresh(c)
        let lh = c.lineHeight
        let centre = CGFloat(EditorFolding.ribbonCentre(codeColumn: Double(c.gutterWidth)))
        let strip = CGFloat(EditorFolding.ribbonStripWidth)
        let braces = folds.allRegions.filter { $0.kind == .braces }
        for n in lines {
            guard let r = FoldRegions.innermost(braces, containing: n + 1) else { continue }
            ctx.fill(Path(CGRect(x: centre - strip / 2, y: top(n), width: strip, height: lh)),
                     with: .color(hex(EditorFolding.ribbonLevel(depth: r.depth, dark: colors.dark))))
        }
        guard let h = folds.hover else { return }
        let inside = lines.filter { h.contains(line: $0 + 1) }
        guard let a = inside.first, let z = inside.last else { return }
        let w = CGFloat(EditorFolding.ribbonHoverWidth)
        let box = CGRect(x: centre - w / 2, y: top(a), width: w, height: top(z) + lh - top(a))
        let look = EditorFolding.ribbonHover(dark: colors.dark)
        let capsule = Path(roundedRect: box.insetBy(dx: 0.5, dy: 0.5), cornerRadius: w / 2 - 0.5)
        ctx.fill(capsule, with: .color(hex(look.fill)))
        ctx.stroke(capsule, with: .color(hex(look.sides)), lineWidth: 1)
        // The ends, lighter: the top and bottom caps.
        ctx.drawLayer { layer in
            var caps = Path(CGRect(x: box.minX - 1, y: box.minY - 1, width: box.width + 2, height: w / 2 + 1))
            caps.addRect(CGRect(x: box.minX - 1, y: box.maxY - w / 2, width: box.width + 2, height: w / 2 + 1))
            layer.clip(to: caps)
            layer.stroke(capsule, with: .color(hex(look.ends)), lineWidth: 1)
        }
    }

    // MARK: P-072

    /// The underline under a line's first word: a warning's straight, an
    /// error's dotted (the Linux issues carry no column).
    func drawIssueUnderlines(_ ctx: inout GraphicsContext, lines: [Int], textX: CGFloat) {
        let c = controller
        let b = c.buffer
        for n in lines {
            guard let i = issues[n + 1] else { continue }
            let r = b.document.lineRange(n)
            let units = b.document.units
            var a = r.lowerBound
            while a < r.upperBound, units[a] == 32 || units[a] == 9 { a += 1 }
            var z = a
            while z < r.upperBound, ![32, 9, 10, 13].contains(units[z]) { z += 1 }
            guard z > a else { continue }
            let p0 = c.position(ofOffset: a, line: n), p1 = c.position(ofOffset: z, line: n)
            let y = top(n) + CGFloat(p0.row) * c.lineHeight + c.lineHeight - 2
            let color = i.isError ? colors.error : Color.yellow
            let t = CGFloat(EditorAnnotationLook.underlineThickness)
            let x1 = p1.row == p0.row ? textX + p1.x : textX + p0.x + c.layout.advance * CGFloat(z - a)
            switch EditorAnnotationLook.underline(error: i.isError) {
            case .straight:
                ctx.fill(Path(CGRect(x: textX + p0.x, y: y, width: x1 - textX - p0.x, height: t)), with: .color(color))
            case .dotted:
                var x = textX + p0.x
                let dot = CGFloat(EditorAnnotationLook.dotLength), gap = CGFloat(EditorAnnotationLook.dotGap)
                while x < x1 {
                    ctx.fill(Path(CGRect(x: x, y: y, width: min(dot, x1 - x), height: t)), with: .color(color))
                    x += dot + gap
                }
            }
        }
    }

    /// The message band at the text's end: the icon tile, then the message.
    func drawIssueBand(_ ctx: inout GraphicsContext, _ i: EditorLineIssue, line n: Int, top y: CGFloat, width: CGFloat, textX: CGFloat) {
        let c = controller
        let b = c.buffer
        let lh = c.lineHeight
        let dark = colors.dark
        let tile = CGFloat(EditorAnnotationLook.tileSize), pad = CGFloat(EditorAnnotationLook.bandPadding)
        let gap = CGFloat(EditorAnnotationLook.bandGap)
        let bandEnd = width - CGFloat(EditorAnnotationLook.bandTrailing)
        var end = b.document.lineRange(n).upperBound
        let units = b.document.units
        while end > b.document.lineRange(n).lowerBound, [10, 13].contains(units[end - 1]) { end -= 1 }
        let textEnd = textX + c.position(ofOffset: end, line: n).x
        let available = bandEnd - (textEnd + 16) - tile - gap - pad * 2
        guard available > 0 else { return }
        let message = Text(verbatim: i.message.components(separatedBy: .newlines).first ?? i.message)
            .font(.system(size: CGFloat(EditorAnnotationLook.messageFontSize))).foregroundStyle(palette.foreground.color)
        let r = ctx.resolve(message)
        let w = min(r.measure(in: CGSize(width: available, height: lh)).width, available)
        let boxW = pad + tile + gap + w + pad
        let box = CGRect(x: bandEnd - boxW, y: y, width: boxW, height: lh)
        ctx.fill(Path(box), with: .color(hex(EditorAnnotationLook.band(error: i.isError, dark: dark))))
        let t = CGRect(x: box.minX + pad, y: box.midY - tile / 2, width: tile, height: tile)
        ctx.fill(Path(roundedRect: t, cornerRadius: CGFloat(EditorAnnotationLook.tileCorner)),
                 with: .color(hex(EditorAnnotationLook.tile(error: i.isError, dark: dark))))
        drawIssueGlyph(&ctx, error: i.isError, in: t.insetBy(dx: 2, dy: 2))
        ctx.draw(r, in: CGRect(x: t.maxX + gap, y: box.minY, width: w, height: box.height))
    }

    /// ⚠ (a triangle with "!") or ⊗ (a circle with a cross), Ycode's own
    /// drawing in the severity's colour.
    private func drawIssueGlyph(_ ctx: inout GraphicsContext, error: Bool, in r: CGRect) {
        if error {
            ctx.fill(Path(ellipseIn: r), with: .color(colors.error))
            var x = Path()
            let k = r.width * 0.22
            x.move(to: CGPoint(x: r.midX - k, y: r.midY - k)); x.addLine(to: CGPoint(x: r.midX + k, y: r.midY + k))
            x.move(to: CGPoint(x: r.midX + k, y: r.midY - k)); x.addLine(to: CGPoint(x: r.midX - k, y: r.midY + k))
            ctx.stroke(x, with: .color(.white), lineWidth: 1.4)
        } else {
            var t = Path()
            t.move(to: CGPoint(x: r.midX, y: r.minY)); t.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); t.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            t.closeSubpath()
            ctx.fill(t, with: .color(Color.yellow))
            ctx.fill(Path(CGRect(x: r.midX - 0.6, y: r.minY + r.height * 0.35, width: 1.2, height: r.height * 0.33)), with: .color(.black))
            ctx.fill(Path(CGRect(x: r.midX - 0.6, y: r.minY + r.height * 0.76, width: 1.2, height: 1.2)), with: .color(.black))
        }
    }

    // MARK: P-058

    /// The fold motion: the open layout in pieces; each moving body is
    /// squashed into its fold line and what is below it slides up.
    mutating func drawFoldMotion(_ ctx: inout GraphicsContext, size: CGSize, folding: Bool, progress: Double, moving: Set<Int>) {
        let c = controller
        let open = CGFloat(FoldMotion.openFraction(progress, folding: folding))
        var blocks: [(top: CGFloat, height: CGFloat)] = []
        for r in c.folds.allRegions where moving.contains(r.startLine) {
            let h = r.hiddenLines
            let a = top(h.lowerBound - 1), z = top(h.upperBound)
            guard z > a, !blocks.contains(where: { a >= $0.top && z <= $0.top + $0.height }) else { continue }
            blocks.removeAll { $0.top >= a && $0.top + $0.height <= z }
            blocks.append((a, z - a))
        }
        blocks.sort { $0.top < $1.top }
        var painter = self
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(palette.background.color))
        var y: CGFloat = 0, shift: CGFloat = 0
        for b in blocks {
            let segTop = y, segBottom = b.top, s = shift
            if segBottom > segTop {
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: 0, y: segTop - s, width: size.width, height: segBottom - segTop)))
                    layer.translateBy(x: 0, y: -s)
                    painter.drawContent(&layer, size: size)
                }
            }
            let h = b.height * open
            if h > 0.5 {
                ctx.drawLayer { layer in
                    layer.clip(to: Path(CGRect(x: 0, y: b.top - s, width: size.width, height: h)))
                    layer.translateBy(x: 0, y: b.top - s)
                    layer.scaleBy(x: 1, y: open)
                    layer.translateBy(x: 0, y: -b.top)
                    painter.drawContent(&layer, size: CGSize(width: size.width, height: b.top + b.height + 1))
                }
            }
            shift += b.height * (1 - open)
            y = b.top + b.height
        }
        let s = shift, segTop = y
        ctx.drawLayer { layer in
            layer.clip(to: Path(CGRect(x: 0, y: segTop - s, width: size.width, height: size.height - segTop + s)))
            layer.translateBy(x: 0, y: -s)
            painter.drawContent(&layer, size: CGSize(width: size.width, height: size.height + s))
        }
    }
}

/// The lines with a MARK separator (`// MARK: -`), per text revision.
@MainActor
enum EditorMarkLines {
    private static var cache: [ObjectIdentifier: (revision: Int, lines: Set<Int>)] = [:]

    static func lines(_ c: SourceEditorController) -> Set<Int> {
        let key = ObjectIdentifier(c)
        let rev = c.buffer.textRevision
        if let hit = cache[key], hit.revision == rev { return hit.lines }
        let lines = Set(EditorDisplayModel.markSeparatorLines(in: c.buffer.text))
        if cache.count > 64 { cache.removeAll() }
        cache[key] = (rev, lines)
        return lines
    }
}
