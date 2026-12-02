import Foundation
import OVPlatform
import Testing
#if OPENVIEWS_RENAMED
@testable import OpenViews
@testable import OpenViewsCore
#else
@testable import SwiftUI
@testable import SwiftUICore
#endif

// B6-OPENVIEWS piece 2: draggable split dividers (L-147) with the resize
// pointer, and the tab bar (P-063 editor tabs, P-032 window tabs).

@MainActor
@Suite("Beta 6: split dividers")
struct SplitDividerTests {
    /// Two editor-like panes that take presses themselves (as the Linux
    /// IDE's source editor does with a high-priority gesture).
    struct Panes: View {
        let log: EventLog
        var body: some View {
            HSplitView {
                Color.red.highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { _ in log.add("left") })
                Color.blue.highPriorityGesture(DragGesture(minimumDistance: 0).onChanged { _ in log.add("right") })
            }
            .splitDividerColor(.green)
        }
    }

    @Test func theBandOverTheNextPaneDragsTheDivider() {
        let log = EventLog()
        let h = Harness(size: CGSize(width: 401, height: 300)) { Panes(log: log) }
        guard let left = h.frame(of: .red), let right = h.frame(of: .blue) else { Issue.record("panes"); return }
        #expect(left.width == 200 && right.width == 200)
        // 3 points into the right pane: still the divider's band.
        let x = right.minX + 3
        h.drag(from: CGPoint(x: x, y: 150), delta: CGSize(width: 10, height: 0), steps: 5, at: 1.0)
        #expect(!log.contains("right"))
        #expect(h.frame(of: .red)?.width == 250)
        #expect(h.frame(of: .blue)?.width == 150)
        // Outside the band the pane has the press.
        h.drag(from: CGPoint(x: (h.frame(of: .blue)?.minX ?? 0) + 20, y: 150), delta: CGSize(width: 5, height: 0), steps: 2, at: 2.0)
        #expect(log.contains("right"))
    }

    @Test func theDividerTakesItsColourAndThePointerShowsTheResizeArrows() {
        let log = EventLog()
        let h = Harness(size: CGSize(width: 401, height: 300)) { Panes(log: log) }
        guard let d = h.frame(where: { $0 is SplitDivider }) else { Issue.record("divider"); return }
        #expect(d.width == 1)
        var colours: [Color] = []
        h.window.graph.root?.forEachNode { n in
            if n.view is SplitDivider { n.forEachNode { if let c = $0.view as? _ShapeView<Rectangle, Color> { colours.append(c.style) } } }
        }
        #expect(colours.first == .green)
        h.hover(CGPoint(x: d.midX + 2, y: 100), at: 1.0)
        h.run(until: 1.05)
        #expect(h.backend.cursors.last == .resizeLeftRight)
        // Held: the shape stays while the drag leaves the band.
        h.pointer(.down, CGPoint(x: d.midX + 2, y: 100), at: 1.1, kind: .mouse)
        h.pointer(.moved, CGPoint(x: d.midX + 60, y: 100), at: 1.2, kind: .mouse)
        h.run(until: 1.2)
        #expect(h.backend.cursors.last == .resizeLeftRight)
        h.pointer(.up, CGPoint(x: d.midX + 60, y: 100), at: 1.3, kind: .mouse)
        h.run(until: 1.3)
        // Released over a pane: the arrow again.
        h.hover(CGPoint(x: d.midX + 90, y: 100), at: 1.4)
        h.run(until: 1.45)
        #expect(h.backend.cursors.last == .arrow)
    }
}

@MainActor
@Suite("Beta 6: tab bar")
struct TabBarTests {
    @MainActor
    final class Model {
        var items = [DocumentTabItem(id: 1, title: "One", helpTitle: "One.swift", helpDetail: "App ⟩ Sources"),
                     DocumentTabItem(id: 2, title: "Two"), DocumentTabItem(id: 3, title: "Three")]
        var selection: Int? = 1
        var closed: [Int] = []
        var pins: [Int] = []
    }

    struct Probe: View {
        let model: Model
        @State var tick = 0
        var body: some View {
            let m = model
            VStack(spacing: 0) {
                DocumentTabBar(m.items, selection: Binding(get: { m.selection }, set: { m.selection = $0; tick += 1 }),
                       onClose: { id in m.closed.append(id); m.items.removeAll { $0.id == id }; tick += 1 },
                       onTogglePin: { id in m.pins.append(id); tick += 1 })
                Color.black
            }
            .id(tick >= 0 ? 0 : 1)
        }
    }

    func tabFrames(_ h: Harness) -> [CGRect] {
        var out: [CGRect] = []
        h.window.graph.root?.forEachNode { n in
            if String(describing: type(of: n.view)).hasPrefix("DocumentTab<"), let f = HitTesting.frame(of: n, mirrorWidth: nil) { out.append(f) }
        }
        return out.sorted { $0.minX < $1.minX }
    }

    /// The drawn (animating) frames of the window's nodes.
    func presented(_ h: Harness) -> [CGRect] {
        var out: [CGRect] = []
        h.window.graph.root?.forEachNode { n in
            for i in n.frameAnimators.keys { if let r = n.presentedFrame(index: i) { out.append(r) } }
        }
        return out
    }

    func capsuleFrame(_ h: Harness) -> CGRect? {
        var out: CGRect?
        h.window.graph.root?.forEachNode { n in
            if out == nil, n.view is _ShapeView<TabCapsule, Color>, let f = HitTesting.frame(of: n, mirrorWidth: nil), f.width > 0 { out = f }
        }
        return out
    }

    @Test func tabsShareTheTrackAndAPressSelects() {
        let m = Model()
        let h = Harness(size: CGSize(width: 606, height: 200)) { Probe(model: m) }
        let f = tabFrames(h)
        #expect(f.count == 3)
        // 606 − 2 × 3 inset − 2 × 2 spacing = 596, three equal tabs.
        #expect(f.allSatisfy { abs($0.width - 596.0 / 3) < 0.01 && $0.height == 24 })
        #expect(abs(f[0].minX - 3) < 0.01 && abs(f[0].minY - 3) < 0.01)
        #expect(capsuleFrame(h).map { abs($0.minX - f[0].minX) < 0.5 } == true)
        // Mouse-down on the third tab selects it; the capsule slides there in
        // ≈ 5 frames.
        h.pointer(.down, f[2].center, at: 1.0, kind: .mouse)
        h.run(until: 1.0)
        #expect(m.selection == 3)
        h.pointer(.up, f[2].center, at: 1.05, kind: .mouse)
        h.run(until: 1.04)
        // Hit testing has the new frame at once; the drawn one slides.
        #expect(presented(h).contains { abs($0.width - 596.0 / 3) < 0.5 && $0.minX > f[0].minX + 1 && $0.minX < f[2].minX - 1 })
        h.run(until: 1.2)
        #expect(capsuleFrame(h).map { abs($0.minX - f[2].minX) < 0.5 } == true)
    }

    @Test func closeClosesOnReleaseInsideOnlyAndTheTabCollapses() {
        let m = Model()
        let h = Harness(size: CGSize(width: 606, height: 200)) { Probe(model: m) }
        let f = tabFrames(h)
        // The × sits at the tab's leading end: 3 + 18/2 into the tab.
        let x = CGPoint(x: f[1].minX + 3 + 9, y: f[1].midY)
        h.hover(x, at: 1.0)
        // Pressed, then released outside the ×: nothing closes.
        h.pointer(.down, x, at: 1.1, kind: .mouse)
        h.pointer(.moved, CGPoint(x: x.x + 60, y: x.y), at: 1.2, kind: .mouse)
        h.pointer(.up, CGPoint(x: x.x + 60, y: x.y), at: 1.3, kind: .mouse)
        h.run(until: 1.3)
        #expect(m.closed.isEmpty)
        // A click closes it; the tab collapses over ≈ 250 ms while the
        // others widen.
        h.hover(x, at: 2.0)
        h.tap(x, at: 2.1)
        #expect(m.closed == [2])
        h.run(until: 2.25)
        // Mid-collapse the two left widen between their old and new widths.
        #expect(presented(h).contains { $0.height == 24 && $0.width > 596.0 / 3 + 1 && $0.width < 298 })
        h.run(until: 2.6)
        let end = tabFrames(h)
        #expect(end.count == 2)
        #expect(end.allSatisfy { abs($0.width - 299) < 0.01 })
    }

    @Test func pinButtonAndAccessibility() {
        let m = Model()
        let h = Harness(size: CGSize(width: 606, height: 200)) { Probe(model: m) }
        let f = tabFrames(h)
        // The selected tab shows its pin at the trailing end.
        h.tap(CGPoint(x: f[0].maxX - 3 - 9, y: f[0].midY), at: 1.0)
        #expect(m.pins == [1])
        let all = AccessibilityTree.build(h.window).flattened.map(\.description)
        #expect(all.contains { $0.hasPrefix("tabList") })
        #expect(all.contains { $0.hasPrefix("tab label=One") && $0.contains("selected") })
        #expect(all.contains { $0.hasPrefix("tab label=Two") })
    }

    @Test func theRichTooltipComesAfterTheTabDelay() {
        let m = Model()
        let h = Harness(size: CGSize(width: 606, height: 200)) { Probe(model: m) }
        let f = tabFrames(h)
        h.hover(f[0].center, at: 1.0)
        h.run(until: 2.05)
        #expect(h.window.services.tooltips.current == nil)
        h.run(until: 2.15)
        let tip = h.window.services.tooltips.current
        #expect(tip?.text == "One.swift\nApp ⟩ Sources")
        #expect(tip?.styled != nil)
    }
}
