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

// B6-OPENVIEWS piece 3: `windowResizability(.contentMinSize)` — the window's
// minimum follows its content's minimum while it is open (B6-MOTION: the
// workspace window stops at ≈ 503 pt with the inspector shown, ≈ 410 pt
// without; `specs/ide/window-layout.md` §4.1).

@MainActor
final class MinimumModel {
    var inspector = true
    var invalidate: () -> Void = {}
}

struct MinimumApp: App {
    @MainActor static var model = MinimumModel()
    @MainActor static var resizability = WindowResizability.contentMinSize

    var body: some Scene {
        WindowGroup { MinimumContent(model: Self.model) }
            .defaultSize(width: 900, height: 500)
            .windowResizability(Self.resizability)
    }
}

struct MinimumContent: View {
    let model: MinimumModel
    @State private var tick = 0
    var body: some View {
        let _ = tick
        HStack(spacing: 0) {
            Color.gray.frame(minWidth: 300, maxWidth: .infinity)
            if model.inspector { Color.blue.frame(minWidth: 202, maxWidth: 260) }
        }
        // The IDE's own rule on its root (NarrowWindowLayout).
        .frame(minWidth: model.inspector ? 503 : 410, minHeight: 200)
        .onAppear { model.invalidate = { tick += 1 } }
    }
}

@MainActor
@Suite("Beta 6: window minimum size")
struct WindowMinimumSizeTests {
    func launch(_ r: WindowResizability) -> (HeadlessBackend, AppHost) {
        MinimumApp.model = MinimumModel()
        MinimumApp.resizability = r
        let backend = HeadlessBackend()
        let host = AppHost(MinimumApp.self, backend: backend)
        host.makePresenter = { _ in nil }
        host.launch()
        host.run(until: 0.5)
        return (backend, host)
    }

    @Test func theMinimumFollowsTheContent() {
        let (_, host) = launch(.contentMinSize)
        let w = host.windows[0]
        guard let pw = w.platform as? HeadlessWindow else { Issue.record("window"); return }
        #expect(pw.minimumSize == CGSize(width: 503, height: 200))
        // A drag to 450 stops at 503.
        pw.setSize(CGSize(width: 450, height: 400))
        host.run(until: 0.6)
        #expect(pw.size.width == 503)
        // The inspector hides: the minimum is the toolbar's 410.
        MinimumApp.model.inspector = false
        MinimumApp.model.invalidate()
        host.run(until: 0.7)
        #expect(pw.minimumSize == CGSize(width: 410, height: 200))
        pw.setSize(CGSize(width: 400, height: 400))
        host.run(until: 0.8)
        #expect(pw.size.width == 410)
        // Shown again in a 410-pt window: the window grows to 503.
        MinimumApp.model.inspector = true
        MinimumApp.model.invalidate()
        host.run(until: 0.9)
        #expect(pw.minimumSize?.width == 503)
        #expect(pw.size.width == 503)
    }

    @Test func automaticLeavesTheWindowAlone() {
        let (_, host) = launch(.automatic)
        guard let pw = host.windows[0].platform as? HeadlessWindow else { Issue.record("window"); return }
        #expect(pw.minimumSize == nil)
        pw.setSize(CGSize(width: 300, height: 150))
        host.run(until: 0.6)
        #expect(pw.size.width == 300)
    }
}
