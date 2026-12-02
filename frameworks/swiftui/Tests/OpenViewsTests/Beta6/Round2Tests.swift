import Foundation
import OVPlatform
import OVRender
import Testing
#if OPENVIEWS_RENAMED
@testable import OpenViews
@testable import OpenViewsCore
#else
@testable import SwiftUI
@testable import SwiftUICore
#endif

// B6-OPENVIEWS round 2: Undo/Redo titles, window commands, Settings
// sizing and style, opening a menu from code, the font and colour panels,
// Hide Others / Show All, `accessibilityRoleDescription`, and the headless
// back end's wall clock.

@MainActor
final class TitledSurface: TextSurfaceClient, FontPanelTarget {
    var connection: TextSurfaceConnection?
    var fonts: [FontPanelSelection] = []
    func surfaceConnected(_ connection: TextSurfaceConnection?) { self.connection = connection }
    func surfaceInsertText(_ text: String) {}
    func surfaceSetMarkedText(_ text: String, cursor: Int) {}
    func surfaceHandleKey(_ event: KeyEvent) -> Bool { false }
    var surfaceCaretRect: CGRect { .zero }
    func surfaceFocusChanged(_ focused: Bool) {}
    func surfaceCanPerform(_ command: TextSurfaceCommand) -> Bool { command == .undo }
    func surfacePerform(_ command: TextSurfaceCommand) {}
    func surfaceMenuTitle(for command: TextSurfaceCommand) -> String? { command == .undo ? "Undo Typing" : nil }
    var fontPanelSelection: FontPanelSelection? { FontPanelSelection(family: "Noto Sans", size: 15) }
    func fontPanelChanged(_ selection: FontPanelSelection) { fonts.append(selection) }
}

@MainActor
@Suite("Beta 6 round 2: menus, panels, accessibility")
struct Round2MenuTests {
    struct SurfaceProbe: View {
        let client: TitledSurface
        let trigger: MenuTrigger
        @FocusState var focused: Bool
        var body: some View {
            VStack {
                Color.gray.frame(width: 200, height: 80).textSurface(client).focused($focused)
                // An Edit menu opened from code once the surface has focus.
                Menu("Edit") {
                    EditCommandItem(command: .undo)
                    EditCommandItem(command: .redo)
                }
                .menuTrigger(trigger)
            }
            .onAppear { focused = true }
        }
    }

    @Test func undoAndRedoTakeTheSurfacesTitles() {
        let client = TitledSurface()
        let trigger = MenuTrigger()
        let h = Harness { SurfaceProbe(client: client, trigger: trigger) }
        h.run(until: 1.0)
        trigger.open()
        h.run(until: 1.2)
        guard let popup = h.host.windows.first(where: { $0.isPopup }) else { Issue.record("menu"); return }
        let labels = AccessibilityTree.build(popup).flattened.compactMap(\.label)
        #expect(labels.contains { $0.hasPrefix("Undo Typing") }, "\(labels)")
        #expect(labels.contains { $0.hasPrefix("Redo,") })
        // The focused surface became the font panel's target.
        #expect(EditingPanels.fontTarget === client)
        EditingPanels.model.setFont(FontPanelSelection(family: "Inter", typeface: "Bold", size: 18, weight: 700))
        #expect(client.fonts.last?.family == "Inter" && client.fonts.last?.size == 18)
    }

    struct MenuProbe: View {
        let trigger: MenuTrigger
        var body: some View {
            Menu("Symbols") {
                Button("One") {}
                Button("Two") {}
            }
            .menuTrigger(trigger)
            .frame(width: 120)
        }
    }

    @Test func aTriggerOpensTheMenuFromCode() {
        let trigger = MenuTrigger()
        let h = Harness { MenuProbe(trigger: trigger) }
        #expect(trigger.isConnected)
        #expect(!trigger.isOpen)
        trigger.open()
        h.run(until: 1.0)
        #expect(trigger.isOpen)
        #expect(h.host.windows.contains { $0.isPopup })
        trigger.open()            // open already: stays open
        #expect(trigger.isOpen)
        trigger.close()
        h.run(until: 1.1)
        #expect(!trigger.isOpen)
    }

    @Test func roleDescriptionReachesTheTreeAndATSPI() {
        let h = Harness {
            Color.gray.frame(width: 100, height: 40)
                .accessibilityElement()
                .accessibilityLabel("Editor")
                .accessibilityRoleDescription("source editor")
        }
        let all = AccessibilityTree.build(h.window).flattened
        #expect(all.contains { $0.label == "Editor" && $0.roleDescription == "source editor" })
        #expect(all.map(\.description).contains { $0.contains("roleDescription=source editor") })
    }

    @Test func colourWellAndColourPanel() {
        final class Box2 { var color = Color.red }
        let box = Box2()
        let h = Harness {
            ColorPicker("Text", selection: Binding(get: { box.color }, set: { box.color = $0 }))
        }
        guard let well = h.frame(where: { $0 is _ShapeView<RoundedRectangle, Color> }) else { Issue.record("well"); return }
        h.tap(well.center, at: 1.0)
        #expect(EditingPanels.colorTarget != nil)
        // The panel's hex code sets the well's colour.
        if let c = ColorMath.parseHex("#336699") { EditingPanels.model.setColor(c) }
        #expect(ColorMath.hex(box.color.resolve(in: EnvironmentValues())) == "#336699")
        // HSB round trip.
        let hsb = ColorMath.hsb(Color.Resolved(red: 0.2, green: 0.4, blue: 0.6))
        #expect(ColorMath.hex(ColorMath.color(h: hsb.h, s: hsb.s, b: hsb.b, opacity: 1)) == "#336699")
    }

    @Test func thePanelsRender() {
        let h = Harness(size: CGSize(width: 600, height: 400)) {
            VStack { FontPanel(); ColorPanel() }
        }
        let labels = AccessibilityTree.build(h.window).flattened.compactMap(\.label)
        #expect(labels.contains("Fonts"))
        #expect(labels.contains("Colors"))
        #expect(!FontPanelCatalog.faces.isEmpty)
    }
}

// MARK: - Windows

struct Round2App: App {
    var body: some Scene {
        WindowGroup { Round2Window() }
            .defaultSize(width: 600, height: 400)
        SettingsScene { Color.gray.frame(idealWidth: 500, idealHeight: 300) }
            .windowStyle(.hiddenTitleBar)
    }
}

struct Round2SizedApp: App {
    var body: some Scene {
        WindowGroup { Round2Window() }
            .defaultSize(width: 600, height: 400)
        SettingsScene { Color.gray.frame(idealWidth: 500, idealHeight: 300) }
            .defaultSize(width: 700, height: 250)
    }
}

@MainActor
enum Round2Probe {
    static var controls: WindowControls?
}

struct Round2Window: View {
    @Environment(\.windowControls) private var controls
    var body: some View {
        let _ = { Round2Probe.controls = controls }()
        Color.white
    }
}

@MainActor
@Suite("Beta 6 round 2: window commands")
struct Round2WindowTests {
    func launch<A: App>(_ app: A.Type = Round2App.self) -> (HeadlessBackend, AppHost) {
        Round2Probe.controls = nil
        let backend = HeadlessBackend()
        let host = AppHost(app, backend: backend)
        host.makePresenter = { _ in nil }
        host.launch()
        host.run(until: 0.5)
        return (backend, host)
    }

    @Test func fullScreenZoomMinimizeFrontAndFrame() {
        let (_, host) = launch()
        guard let c = Round2Probe.controls, let pw = host.windows.first?.platform as? HeadlessWindow else {
            Issue.record("controls")
            return
        }
        c.toggleFullScreen()
        #expect(c.isFullScreen && pw.isFullscreen)
        c.toggleFullScreen()
        #expect(!c.isFullScreen)
        c.zoom()
        #expect(c.isZoomed)
        c.zoom()
        #expect(!c.isZoomed)
        c.minimize()
        #expect(pw.isMinimized)
        let before = pw.activations
        c.bringToFront()
        #expect(!pw.isMinimized && pw.activations == before + 1)
        c.setFrame(origin: CGPoint(x: 40, y: 60), size: CGSize(width: 700, height: 500))
        #expect(c.frame?.origin == CGPoint(x: 40, y: 60))
        #expect(c.frame?.size == CGSize(width: 700, height: 500))
        // Show All brings minimised windows back; Hide Others is refused.
        c.minimize()
        ApplicationWindows.showAll()
        #expect(!pw.isMinimized)
        #expect(!ApplicationWindows.canHideOthers && !ApplicationWindows.hideOthers())
    }

    func settingsWindow(_ host: AppHost) -> HeadlessWindow? {
        host.openSettings()
        host.run(until: 1.0)
        return host.windows.first { $0.sceneIndex == 1 && !$0.isPopup }?.platform as? HeadlessWindow
    }

    @Test func settingsHasAHiddenTitleBarAndKeepsItsIdealSizeAsMinimum() {
        let (_, host) = launch()
        guard let s = settingsWindow(host) else { Issue.record("settings"); return }
        #expect(!s.isDecorated)
        #expect(s.size == CGSize(width: 500, height: 300))
        #expect(s.minimumSize == CGSize(width: 500, height: 300))
    }

    @Test func settingsDefaultSizeOpensLargerWithTheIdealMinimum() {
        let (_, host) = launch(Round2SizedApp.self)
        guard let s = settingsWindow(host) else { Issue.record("settings"); return }
        #expect(s.size == CGSize(width: 700, height: 300))
        #expect(s.minimumSize == CGSize(width: 500, height: 300))
    }
}

// MARK: - Headless wall clock

@MainActor
@Suite("Beta 6 round 2: headless back end in an app run")
struct HeadlessWallClockTests {
    /// (A test cannot run the app's loop: it already runs inside the main
    /// queue, which cannot be served again from within. The IDE's headless
    /// run with `OV_QUIT_AFTER` checks that part; docs/beta6/b6-openviews.md.)
    @Test func theClockFollowsTheWallClockWhenNothingIsDue() {
        let backend = HeadlessBackend(followsWallClock: true)
        let start = Date()
        while Date().timeIntervalSince(start) < 0.3 { _ = backend.waitForEvents(until: nil) }
        #expect(backend.now >= 0.25)
        #expect(backend.idleWaits > 0)
        // A deadline is waited for on the wall clock, not jumped to.
        let t = backend.now
        _ = backend.waitForEvents(until: t + 10)
        #expect(backend.now - t < 1)
        // Tests' back end keeps the virtual clock: it jumps.
        let virtual = HeadlessBackend()
        _ = virtual.waitForEvents(until: 5)
        #expect(virtual.now == 5)
    }
}

@MainActor
@Suite("Beta 6 round 2: extras")
struct Round2ExtrasTests {
    @Test func pencilSymbolsExist() {
        #expect(SymbolArtwork.all["pencil"] != nil)
        #expect(SymbolArtwork.all["pencil.line"] != nil)
    }

    @Test func tabsWaitBeforeCollapsingAndTakeAPinGlyph() {
        #expect(DocumentTabBarStyle.editor.closeDelay == 0.07)
        let h = Harness(size: CGSize(width: 400, height: 100)) {
            DocumentTabBar([DocumentTabItem(id: 1, title: "A", isPinned: true)], selection: .constant(1), onTogglePin: { _ in })
                .pinGlyph { pinned in Image(systemName: pinned ? "pencil" : "pencil.line") }
        }
        var images: [String] = []
        h.window.graph.root?.forEachNode { n in
            if let i = n.view as? Image, case .system(let name) = i.source { images.append(name) }
        }
        #expect(images.contains("pencil"))
    }

    struct Splits: View {
        let saved: Box<[CGFloat]>
        var body: some View {
            HSplitView {
                Color.red
                Color.blue
            }
            .splitViewPositions(Binding(get: { saved.value }, set: { saved.value = $0 }))
        }
    }

    @Test func splitPositionsAreSavedAndRestored() {
        let saved = Box<[CGFloat]>([])
        let h = Harness(size: CGSize(width: 401, height: 200)) { Splits(saved: saved) }
        guard let d = h.frame(where: { $0 is SplitDivider }) else { Issue.record("divider"); return }
        h.drag(from: CGPoint(x: d.midX, y: 100), delta: CGSize(width: -10, height: 0), steps: 5, at: 1.0)
        #expect(saved.value == [150, 250])
        // A new split view with the saved positions starts there.
        let h2 = Harness(size: CGSize(width: 401, height: 200)) { Splits(saved: saved) }
        #expect(h2.frame(of: .red)?.width == 150)
    }

    @Test func aTooltipIsPlacedInTheWindowNotInSmallerContent() {
        let h = Harness(size: CGSize(width: 400, height: 300)) {
            Color.gray.frame(width: 100, height: 40).help("Build and then run the current scheme")
        }
        h.hover(CGPoint(x: 200, y: 150), at: 1.0)
        h.run(until: 2.0)
        var widths: [CGFloat] = []
        h.window.graph.root?.forEachNode { n in
            if n.view is _ShapeView<RoundedRectangle, Color>, let f = HitTesting.frame(of: n, mirrorWidth: nil) { widths.append(f.width) }
        }
        #expect(widths.contains { $0 > 150 })
    }

    /// A scroll container that hugs its content (asked for tall Quick Help
    /// bodies): SwiftUI's `ViewThatFits` over the content and a `ScrollView`
    /// of it does it without new API; checked here on OpenViews.
    struct Hugging: View {
        let rows: Int
        var body: some View {
            let body = VStack(spacing: 0) { ForEach(0..<rows, id: \.self) { _ in Color.red.frame(width: 100, height: 20) } }
            ViewThatFits(in: .vertical) {
                body
                ScrollView { body }
            }
            .frame(maxHeight: 200)
        }
    }

    @Test func viewThatFitsHugsShortContentAndScrollsTallContent() {
        let short = Harness(size: CGSize(width: 300, height: 400)) { Hugging(rows: 3) }
        func height(_ h: Harness) -> CGFloat? { h.frame { String(describing: type(of: $0)).hasPrefix("ViewThatFits") }?.height }
        #expect(height(short) == 60)
        let tall = Harness(size: CGSize(width: 300, height: 400)) { Hugging(rows: 30) }
        #expect(height(tall) == 200)
    }
}
