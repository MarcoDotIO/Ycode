import Foundation
import SwiftUI
import YcodeEditorKit
import YcodeIDECore
import YcodeIDEShell

/// The minimap's landmarks on Linux (beta 6, B6-TEXT; `parity-inventory.md`
/// P-056; `MinimapLandmarks`), as the macOS editor's `MinimapLandmarkView`:
/// Mark titles in bold under a rule, a "Minimap Landmark" element per MARK
/// and declaration, a chip (kind tile and name) left of the minimap 171 ms
/// after the pointer rests on a landmark's bar, a click that scrolls there
/// in about 210 ms, and a drag of the visible region's box that moves the
/// text by the pointer's travel at 1/6 scale. It lies over the minimap
/// (`EditorPanes.swift`) and takes its clicks and drags.
struct MinimapLandmarkLayer: View {
    let controller: SourceEditorController
    let colors: ShellColors
    let palette: SourcePalette
    /// The minimap's column: separator, minimap and scroll lane.
    var width: CGFloat

    var lane: CGFloat { CGFloat(EditorMetrics.scrollerLane - EditorMetrics.minimapStrip) }
    static let chipRoom: CGFloat = 360

    var body: some View {
        let c = controller
        let state = MinimapLandmarkState.of(c)
        ZStack(alignment: .topTrailing) {
            // The chip, left of the minimap (it never takes the pointer).
            Canvas { ctx, size in
                drawChip(&ctx, size: size, state: state)
            }
            .frame(width: width + Self.chipRoom)
            .offset(x: 0)
            .allowsHitTesting(false)
            Canvas { ctx, size in
                drawMarks(&ctx, size: size, state: state)
            }
            .frame(width: width)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { v in
                    if state.drag == nil {
                        state.press(c, at: v.startLocation, height: state.height)
                    }
                    if v.location != v.startLocation { state.dragged(c, to: v.location) }
                }
                .onEnded { _ in state.drag = nil })
            .onContinuousHover { phase in
                if case .active(let p) = phase { state.hover(c, at: p) } else { state.hover(c, at: nil) }
            }
            .accessibilityElement(children: .contain)
            .overlay {
                // One element per landmark (a "Minimap Landmark").
                ZStack(alignment: .topLeading) {
                    ForEach(Array(state.landmarks(c).enumerated()), id: \.offset) { _, l in
                        Color.clear
                            .frame(width: 1, height: 1)
                            .accessibilityElement()
                            .accessibilityLabel(Text(verbatim: l.title.isEmpty ? "MARK" : l.title))
                            .minimapLandmarkRole()
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .frame(width: width, alignment: .trailing)
        .shellTarget("minimap landmarks")
    }

    // MARK: Drawing

    private func drawMarks(_ ctx: inout GraphicsContext, size: CGSize, state: MinimapLandmarkState) {
        let c = controller
        state.height = size.height
        state.barWidth = size.width - lane
        let sep = CGFloat(EditorMetrics.minimapSeparator)
        let titleFont = Font.system(size: CGFloat(MinimapLandmarks.titleFontSize), weight: .bold)
        for l in state.landmarks(c) where l.isMark {
            let y = state.y(c, line: l.line)
            guard y > -20, y < size.height + 4 else { continue }
            ctx.fill(Path(CGRect(x: sep, y: y - 1, width: size.width - lane - sep, height: CGFloat(MinimapLandmarks.ruleHeight))), with: .color(colors.separator))
            guard !l.title.isEmpty else { continue }
            let t = ctx.resolve(Text(verbatim: l.title).font(titleFont).foregroundStyle(colors.label.opacity(MinimapLandmarks.titleInk)))
            let m = t.measure(in: CGSize(width: size.width - lane - sep - 2, height: 40))
            ctx.fill(Path(CGRect(x: sep, y: y, width: size.width - lane - sep, height: ceil(m.height) + CGFloat(MinimapLandmarks.titleTopPad))),
                     with: .color(palette.background.color))
            let x = sep + CGFloat(EditorMetrics.minimapTextInset)
            ctx.draw(t, in: CGRect(x: x, y: y + CGFloat(MinimapLandmarks.titleTopPad), width: max(0, size.width - lane - x - 2), height: m.height))
        }
        // The issues' marks (`editor-depth-observed.md` §10), one row each.
        for (line, issue) in state.issues {
            ctx.fill(Path(CGRect(x: sep, y: state.y(c, line: line) - 0.5, width: size.width - lane - sep, height: CGFloat(EditorMetrics.minimapLinePitch))),
                     with: .color(hex(EditorAnnotationLook.minimapMark(error: issue.isError, dark: colors.dark)).opacity(EditorAnnotationLook.minimapMarkOpacity)))
        }
        if let h = state.hovered, state.chipShown {
            let y = state.y(c, line: h.line)
            ctx.fill(Path(CGRect(x: sep, y: y - 0.5, width: size.width - lane - sep, height: CGFloat(EditorMetrics.minimapLinePitch))),
                     with: .color(colors.label.opacity(MinimapLandmarks.hoverBarShade)))
        }
    }

    private func drawChip(_ ctx: inout GraphicsContext, size: CGSize, state: MinimapLandmarkState) {
        guard let l = state.hovered, state.chipShown else { return }
        let c = controller
        let font = Font.system(size: CGFloat(MinimapLandmarks.chipFontSize))
        let name = ctx.resolve(Text(verbatim: l.title).font(font).foregroundStyle(colors.label))
        let nm = name.measure(in: CGSize(width: Self.chipRoom, height: 30))
        let pad = CGFloat(MinimapLandmarks.chipPadding), tile = CGFloat(MinimapLandmarks.chipTile)
        let t = MinimapLandmarks.tile(l.kind)
        let w = min(Self.chipRoom - 8, pad + tile + pad + ceil(nm.width) + pad)   // a kind tile or a MARK's flag
        let h = CGFloat(MinimapLandmarks.chipHeight)
        let barY = state.y(c, line: l.line) + 1
        let y = min(max(0, barY - h / 2), size.height - h)
        let x = size.width - width - CGFloat(MinimapLandmarks.chipGapToMinimap) - w
        let r = CGRect(x: x, y: y, width: w, height: h)
        let corner = CGFloat(MinimapLandmarks.chipCorner)
        let dark = colors.dark
        ctx.fill(Path(roundedRect: r, cornerRadius: corner), with: .color(hex(MinimapLandmarks.chipFill(dark: dark))))
        ctx.stroke(Path(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: corner), with: .color(hex(MinimapLandmarks.chipOutline(dark: dark))), lineWidth: 1)
        var cx = r.minX + pad
        if let t {
            let tr = CGRect(x: cx, y: r.midY - tile / 2, width: tile, height: tile)
            ctx.fill(Path(roundedRect: tr, cornerRadius: 3), with: .color(hex(t.fill)))
            ctx.draw(Text(verbatim: t.letter).font(.system(size: 9, weight: .bold)).foregroundStyle(Color.white), at: CGPoint(x: tr.midX, y: tr.midY))
            cx += tile + pad
        } else {
            // A MARK: a flag (Ycode's own drawing).
            let f = MinimapLandmarks.flagPath(x: Double(cx), y: Double(r.midY - tile / 2), size: Double(tile))
            var pole = Path()
            pole.move(to: CGPoint(x: f.pole.x0, y: f.pole.y0))
            pole.addLine(to: CGPoint(x: f.pole.x0, y: f.pole.y1))
            ctx.stroke(pole, with: .color(colors.label), lineWidth: 1.2)
            var cloth = Path()
            cloth.move(to: CGPoint(x: f.cloth[0].x, y: f.cloth[0].y))
            for p in f.cloth.dropFirst() { cloth.addLine(to: CGPoint(x: p.x, y: p.y)) }
            cloth.closeSubpath()
            ctx.fill(cloth, with: .color(colors.label))
            cx += tile + pad
        }
        ctx.draw(name, in: CGRect(x: cx, y: r.midY - nm.height / 2, width: r.maxX - pad - cx, height: nm.height))
    }

    private func hex(_ v: UInt32) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// A minimap's landmark state: the landmarks (per text revision), the hover,
/// the drag and the click's scroll.
@MainActor
final class MinimapLandmarkState {
    private static var states: [ObjectIdentifier: MinimapLandmarkState] = [:]

    static func of(_ c: SourceEditorController) -> MinimapLandmarkState {
        let key = ObjectIdentifier(c)
        if let s = states[key] { return s }
        let s = MinimapLandmarkState()
        states[key] = s
        return s
    }

    private var cache: (revision: Int, landmarks: [MinimapLandmarks.Landmark])?
    var height: CGFloat = 0
    var barWidth: CGFloat = 0
    /// The open file's inline issues as the editor drew them last (their
    /// minimap marks).
    var issues: [Int: EditorLineIssue] = [:]
    private(set) var hovered: MinimapLandmarks.Landmark?
    private(set) var chipShown = false
    private var hoverTask: Task<Void, Never>?
    var drag: (top: CGFloat, y: CGFloat)?
    private var scroll: (from: CGFloat, to: CGFloat, start: TimeInterval)?
    let timerToken = NSObject()

    func landmarks(_ c: SourceEditorController) -> [MinimapLandmarks.Landmark] {
        let rev = c.buffer.textRevision
        if let hit = cache, hit.revision == rev { return hit.landmarks }
        let language = SourceTokenizer.Language(fileName: (c.document.path as NSString).lastPathComponent)
        let l = MinimapLandmarks.landmarks(in: c.buffer.text, language: language)
        cache = (rev, l)
        return l
    }

    var pitch: CGFloat { CGFloat(EditorMetrics.minimapLinePitch) }
    var scale: CGFloat { CGFloat(EditorMetrics.minimapScale) }
    var topInset: CGFloat { SourceEditorController.topInset * scale }

    /// The minimap's own scroll offset (as `Minimap.offset`).
    func offset(_ c: SourceEditorController) -> CGFloat {
        let content = CGFloat(c.minimapRowCount) * pitch + topInset
        let fraction = c.top / max(1, c.contentHeight - c.viewport.height)
        return CGFloat(EditorMetrics.minimapOffset(contentHeight: Double(content), viewHeight: Double(height), fraction: Double(fraction)))
    }

    /// A 1-based line's bar top in the minimap.
    func y(_ c: SourceEditorController, line: Int) -> CGFloat {
        topInset + CGFloat(c.firstRow(of: line - 1)) * pitch - offset(c)
    }

    func row(_ c: SourceEditorController, atY y: CGFloat) -> Int { Int(floor((y + offset(c) - topInset) / pitch)) }

    /// The visible region's box (y range) in the minimap.
    func box(_ c: SourceEditorController) -> ClosedRange<CGFloat> {
        let top = c.top * scale - offset(c)
        return top...(top + c.viewport.height * scale)
    }

    // MARK: Hover

    func hover(_ c: SourceEditorController, at p: CGPoint?) {
        let hit = p.flatMap { p in
            MinimapLandmarks.landmark(atRow: row(c, atY: p.y), in: landmarks(c), rowOfLine: { c.firstRow(of: $0 - 1) })
        }
        guard hit != hovered else { return }
        hovered = hit
        hoverTask?.cancel()
        if chipShown { chipShown = false; c.invalidate() }
        guard hit != nil else { return }
        hoverTask = Task { [weak self, weak c] in
            try? await Task.sleep(nanoseconds: UInt64(MinimapLandmarks.hoverDelay * 1e9))
            guard !Task.isCancelled, let self, let c else { return }
            self.showChip(c)
        }
    }

    func showChip(_ c: SourceEditorController) {
        guard hovered != nil else { return }
        chipShown = true
        c.invalidate()
    }

    // MARK: Click and drag

    /// A press: in the box it starts a drag; elsewhere the point scrolls to
    /// the middle of the editor in about 210 ms.
    func press(_ c: SourceEditorController, at p: CGPoint, height: CGFloat) {
        if box(c).contains(p.y) {
            drag = (c.top, p.y)
            return
        }
        let docY = (p.y + offset(c)) / scale
        let target = CGFloat(MinimapLandmarks.clickTop(documentY: Double(docY), viewHeight: Double(c.viewport.height)))
        let clamped = min(max(0, target), max(0, c.contentHeight - c.viewport.height))
        animateScroll(c, to: clamped)
        drag = (clamped, p.y)
    }

    func dragged(_ c: SourceEditorController, to p: CGPoint) {
        guard let d = drag else { return }
        scroll = nil
        let top = MinimapLandmarks.dragTop(startTop: Double(d.top), startPointer: Double(d.y), pointer: Double(p.y), scale: Double(scale))
        c.scroll(x: c.left, y: CGFloat(top))
    }

    func animateScroll(_ c: SourceEditorController, to target: CGFloat) {
        guard abs(target - c.top) > 0.5 else { return }
        scroll = (c.top, target, c.now)
        stepScroll(c)
    }

    var isScrolling: Bool { scroll != nil }

    /// One frame of the click's scroll (`elapsed` for tests).
    func stepScroll(_ c: SourceEditorController, elapsed: TimeInterval? = nil) {
        guard let s = scroll else { return }
        let t = elapsed ?? (c.now - s.start)
        let curve = MinimapLandmarks.clickScroll
        let p = curve.progress(elapsed: t + curve.delay)
        c.scroll(x: c.left, y: s.from + (s.to - s.from) * CGFloat(p))
        if t >= curve.duration { scroll = nil; return }
        guard elapsed == nil else { return }
        #if os(Linux)
        c.connection?.setTimer(timerToken, after: Motion.frame) { [weak self, weak c] in
            guard let self, let c else { return }
            self.stepScroll(c)
        }
        #else
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.frame) { [weak self, weak c] in
            guard let self, let c else { return }
            self.stepScroll(c)
        }
        #endif
    }
}

extension View {
    /// "Minimap Landmark" as the element's role description (OpenViews);
    /// Apple's SwiftUI has no such modifier, so the demonstration build
    /// gives it as a hint.
    func minimapLandmarkRole() -> some View {
        #if os(Linux)
        accessibilityRoleDescription(MinimapLandmarks.accessibilityRoleDescription)
        #else
        accessibilityHint(Text(verbatim: MinimapLandmarks.accessibilityRoleDescription))
        #endif
    }
}
