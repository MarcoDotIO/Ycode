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

// B6-OPENVIEWS pieces 4 (popovers kept inside the window) and 5 (tooltip
// colours, `specs/ui/control-states.md` §8).

@Suite("Beta 6: popover placement")
struct PopoverFitTests {
    let window = CGRect(x: 0, y: 0, width: 800, height: 600)

    @Test func belowAndCentredOnTheAnchor() {
        let f = PopoverFit.place(body: CGSize(width: 200, height: 100), anchor: CGRect(x: 300, y: 50, width: 40, height: 20),
                                 edge: nil, area: window)
        #expect(f.edge == .bottom)
        #expect(f.frame == CGRect(x: 220, y: 70, width: 200, height: 111))
        #expect(f.arrowTip == 100)
    }

    @Test func aboveWhenAskedAndFlippedWhenThereIsNoRoom() {
        // Quick Help asks for the top edge.
        let up = PopoverFit.place(body: CGSize(width: 417, height: 132), anchor: CGRect(x: 300, y: 400, width: 40, height: 16),
                                  edge: .top, area: window)
        #expect(up.edge == .top)
        #expect(up.frame.maxY == 400)
        // Near the window's top there is no room above: below instead,
        // never past the window's edge.
        let down = PopoverFit.place(body: CGSize(width: 417, height: 132), anchor: CGRect(x: 300, y: 40, width: 40, height: 16),
                                    edge: .top, area: window)
        #expect(down.edge == .bottom)
        #expect(down.frame.minY == 56)
        #expect(down.frame.minY >= 8)
    }

    @Test func shiftedSidewaysWithTheArrowStillOnTheAnchor() {
        let f = PopoverFit.place(body: CGSize(width: 300, height: 100), anchor: CGRect(x: 760, y: 50, width: 30, height: 20),
                                 edge: .bottom, area: window)
        #expect(f.frame.maxX == 792)
        // The anchor's middle is 775, 283 from the popover's left; the arrow
        // stays clear of the corner (17 + 13 from the right end: 270).
        #expect(f.arrowTip == 270)
    }

    @Test func tooTallForEitherSideIsCutToTheRoom() {
        let f = PopoverFit.place(body: CGSize(width: 200, height: 900), anchor: CGRect(x: 300, y: 200, width: 40, height: 20),
                                 edge: .bottom, area: window)
        #expect(f.edge == .bottom)                          // 372 below, 192 above
        #expect(f.frame.minY == 220 && f.frame.maxY == 592)
    }
}

@MainActor
@Suite("Beta 6: popovers in a window")
struct PopoverWindowTests {
    struct Probe: View {
        let edge: Edge?
        let atBottom: Bool
        @State var shown = true
        var body: some View {
            VStack {
                if atBottom { Spacer() }
                Color.red.frame(width: 60, height: 20)
                    .popover(isPresented: $shown, arrowEdge: edge) {
                        Color.blue.frame(width: 240, height: 150)
                    }
                if !atBottom { Spacer() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    func popup(_ h: Harness) -> HeadlessWindow? {
        h.backend.windows.compactMap { $0 as? HeadlessWindow }.first { $0.popupParent != nil }
    }

    @Test func aPopoverNearTheBottomOpensAboveInsideTheWindow() {
        let h = Harness(size: CGSize(width: 400, height: 300)) { Probe(edge: nil, atBottom: true) }
        h.run(until: 1.0)
        guard let p = popup(h), let a = h.frame(of: .red) else { Issue.record("popover"); return }
        // 150 + 24 padding + 11 arrow = 185 tall; no room below the anchor
        // (at the window's bottom): above it, ending at its top.
        #expect(p.size.height == 185)
        #expect(p.popupOrigin.y + p.size.height == a.minY)
        #expect(p.popupOrigin.y >= 8)
        #expect(abs(p.popupOrigin.x + p.size.width / 2 - a.midX) < 1)
    }

    @Test func arrowEdgeTopPutsItAbove() {
        let h = Harness(size: CGSize(width: 400, height: 400)) { Probe(edge: .top, atBottom: true) }
        h.run(until: 1.0)
        guard let p = popup(h), let a = h.frame(of: .red) else { Issue.record("popover"); return }
        #expect(p.popupOrigin.y + p.size.height == a.minY)
    }
}

@MainActor
@Suite("Beta 6: tooltip look")
struct TooltipLookTests {
    @Test func darkTooltipIsTheSpecsBox() {
        let h = Harness(size: CGSize(width: 400, height: 300)) {
            Color.gray.frame(width: 100, height: 40).help("Build and then run the current scheme")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .preferredColorScheme(.dark)
        }
        h.hover(CGPoint(x: 200, y: 150), at: 1.0)
        h.run(until: 2.0)
        #expect(h.window.services.tooltips.current != nil)
        // The tooltip's box: one line 24 tall, its fill and outline the
        // spec's (found as the rounded rectangles of the tooltip layer).
        var fills: [Color] = []
        var heights: [CGFloat] = []
        var widths: [CGFloat] = []
        h.window.graph.root?.forEachNode { n in
            if let v = n.view as? _ShapeView<RoundedRectangle, Color> {
                fills.append(v.style)
                if let f = HitTesting.frame(of: n, mirrorWidth: nil) { heights.append(f.height); widths.append(f.width) }
            }
        }
        #expect(fills.contains(TooltipAppearance.darkFill))
        #expect(heights.contains(24))
        // It hugs the text (the reference: 214 pt for this text in its font).
        #expect(widths.allSatisfy { $0 < 300 })
        #expect(TooltipAppearance.darkFill == Color(ycodeHex: 0x444446))
        #expect(TooltipAppearance.darkOutline == Color(ycodeHex: 0x101012))
    }
}
