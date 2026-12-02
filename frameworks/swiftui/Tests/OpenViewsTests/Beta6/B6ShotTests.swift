import Foundation
import OVPlatform
import OVRender
import OVText
import Testing
#if OPENVIEWS_RENAMED
@testable import OpenViews
@testable import OpenViewsCore
#else
@testable import SwiftUI
@testable import SwiftUICore
#endif

// B6-OPENVIEWS: screenshots of the new toolkit states for the report
// (`OV_B6_SHOTS=<folder>`; skipped otherwise). Rendered headlessly at 2x
// through the window's real presenter.

@MainActor
@Suite("Beta 6: screenshots", .enabled(if: ProcessInfo.processInfo.environment["OV_B6_SHOTS"] != nil))
struct B6ShotTests {
    let folder = ProcessInfo.processInfo.environment["OV_B6_SHOTS"] ?? ""

    func save(_ h: Harness, _ name: String) {
        for (i, w) in h.backend.windows.enumerated() {
            guard let hw = w as? HeadlessWindow, let f = hw.lastFrame else { continue }
            let png = PNGCodec.encode(PixelImage(size: PixelSize(width: f.width, height: f.height), rgba: f.bytes))
            let suffix = i == 0 ? "" : "-popup\(i)"
            try? png.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)\(suffix).png"))
        }
    }

    struct Tabs: View {
        let dark: Bool
        @State var sel: Int? = 1
        @State var items = [DocumentTabItem(id: 1, title: "ContentView", isPinned: true, helpTitle: "ContentView.swift", helpDetail: "App ⟩ Sources"),
                            DocumentTabItem(id: 2, title: "Model"), DocumentTabItem(id: 3, title: "AppDelegate")]
        var body: some View {
            VStack(spacing: 12) {
                DocumentTabBar(items, selection: $sel, style: .editor, onClose: { id in items.removeAll { $0.id == id } },
                               onTogglePin: { _ in })
                DocumentTabBar(items, selection: $sel, style: .window, onClose: { _ in })
                HSplitView {
                    Color(white: dark ? 0.15 : 0.97)
                    Color(white: dark ? 0.15 : 0.97)
                }
                .frame(height: 80)
                .help("Build and then run the current scheme")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(dark ? Color(white: 0.12) : Color.white)
            .preferredColorScheme(dark ? .dark : .light)
        }
    }

    @Test func tabsSplitsAndTooltip() {
        for dark in [true, false] {
            let h = Harness(size: CGSize(width: 640, height: 260), scale: 2, presenter: true) { Tabs(dark: dark) }
            let name = dark ? "dark" : "light"
            h.run(until: 1.0)
            // Hover the second editor tab (× and pin show), then its ×.
            h.hover(CGPoint(x: 320, y: 15), at: 1.1)
            h.run(until: 1.2)
            save(h, "b6-ov-tabs-hover-\(name)")
            h.hover(CGPoint(x: 212 + 3 + 9 + 3, y: 15), at: 1.3)
            h.run(until: 1.4)
            save(h, "b6-ov-tabs-close-hover-\(name)")
            // The tooltip over the split view.
            h.hover(CGPoint(x: 120, y: 160), at: 2.0)
            h.run(until: 3.7)
            save(h, "b6-ov-tooltip-\(name)")
        }
    }

    struct Carets: View {
        @State var text = "let one = 1\nlet two = 2\nlet three = 3"
        var body: some View {
            TextEditor(text: $text).frame(width: 300, height: 90).padding(10).preferredColorScheme(.dark)
        }
    }

    @Test func multiCursor() {
        let h = Harness(size: CGSize(width: 320, height: 110), scale: 2, presenter: true) { Carets() }
        var state: TextFieldState?
        h.window.graph.root?.forEachNode { if let s = $0.primitiveState as? TextFieldState { state = s } }
        h.tap(CGPoint(x: 60, y: 20), at: 1.0)
        state?.model.setCaret(3)
        state?.model.addCaret(at: 15)
        state?.model.addSelection(TextSelectionRange(anchor: 28, head: 33))
        state?.invalidate()
        h.run(until: 1.1)
        save(h, "b6-ov-multicursor-dark")
    }

    struct Pop: View {
        @State var shown = true
        var body: some View {
            VStack {
                Spacer()
                Text("Anchor").padding(6).background(Color.gray)
                    .popover(isPresented: $shown, arrowEdge: .bottom) {
                        Text("A popover near the window's bottom edge opens above, inside the window.").frame(width: 220)
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 6)
            .preferredColorScheme(.dark)
        }
    }

    @Test func popoverKeptInside() {
        let h = Harness(size: CGSize(width: 400, height: 260), scale: 2, presenter: true) { Pop() }
        h.run(until: 1.0)
        save(h, "b6-ov-popover-dark")
    }

    @Test func fontAndColourPanels() {
        for dark in [true, false] {
            let name = dark ? "dark" : "light"
            let h = Harness(size: CGSize(width: 500, height: 330), scale: 2, presenter: true) {
                FontPanel().preferredColorScheme(dark ? .dark : .light)
            }
            h.run(until: 1.0)
            save(h, "b6-ov-font-panel-\(name)")
            let c = Harness(size: CGSize(width: 330, height: 300), scale: 2, presenter: true) {
                ColorPanel().preferredColorScheme(dark ? .dark : .light)
            }
            c.run(until: 1.0)
            save(c, "b6-ov-color-panel-\(name)")
        }
    }
}
