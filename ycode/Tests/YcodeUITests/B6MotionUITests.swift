import AppKit
import CYcodeTestOffscreen
import Foundation
import QuartzCore
import Testing
@testable import YcodeIDECore
@testable import YcodeUI

/// B6-MOTION on macOS (off screen): the navigator's header rows held for
/// the debug area's slide and a live resize, and freed near the editor's
/// floor; the live resize's per-frame cost (P-201); tooltips in windows
/// that are not key and before any workspace (P-197).
@MainActor
@Suite(.serialized) struct B6MotionUITests {
    typealias R8 = CouncilRound8MotionTests

    func spin(_ seconds: Double, until done: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() { RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
    }

    // MARK: The header hold

    /// The debug area's slide holds the rows from its press to its last frame.
    @Test func theDebugAreaSlideHoldsTheHeaderRows() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try R8.project("b6-debughold", lines: 200)
        let wc = try R8.window(dir)
        defer { wc.window?.orderOut(nil) }
        PaneSlide.offscreen = true
        defer { PaneSlide.offscreen = false }
        #expect(wc.navigator.heldHeaderCounts == nil)
        let showing = wc.debugItem.isCollapsed
        guard wc.slideDebugArea(show: showing) else { Issue.record("no slide"); return }
        let counts = try #require(wc.navigator.heldHeaderCounts, "held from the press")
        #expect(counts.stacks > 0, "\(counts)")
        #expect(wc.navigator.headerHoldState.reasons == [.debugAreaSlide])
        let state = wc.debugAreaSlide
        let press = try #require(state.clock?.press)
        for ms in stride(from: 0.0, through: 600, by: 10) { state.advance(to: press + ms / 1000) }
        #expect(!state.running)
        #expect(wc.navigator.heldHeaderCounts == nil, "released at the last frame")
    }

    /// A live resize holds the rows; near the editor's floor they are free
    /// (the drag may need the navigator narrower before it collapses) until
    /// the resize ends, even during the inspector's slide; at its end every
    /// priority is back.
    @Test func aLiveResizeHoldsTheRowsAndFreesThemNearTheFloor() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try R8.project("b6-resizehold", lines: 200)
        let wc = try R8.window(dir)
        defer { wc.window?.orderOut(nil) }
        let w = try #require(wc.window)
        let nav = wc.navigator
        let before = B5FixCIUITests().headerState(nav)
        wc.noteLiveResizeStart()
        #expect(nav.heldHeaderCounts != nil && nav.headerHoldState.reasons == [.liveResize])
        // The window width at which the editor reaches its floor beside the
        // panes as they are (fix round 1: the panes' widths are read, not
        // assumed, so other workstreams' editor-area changes do not move the
        // premise): navigator + 300 + inspector + two dividers.
        let divider = wc.mainSplit.splitView.dividerThickness
        let floorWidth = nav.view.frame.width + CGFloat(NarrowWindowLayout.editorMinimum) + wc.inspector.view.frame.width + 2 * divider
        print("B6 hold: navigator \(nav.view.frame.width), inspector \(wc.inspector.view.frame.width), floor at \(floorWidth)")
        // Far from the floor: still held.
        w.setFrame(NSRect(x: -6000, y: -6000, width: floorWidth + 200, height: 880), display: false)
        w.contentView?.layoutSubtreeIfNeeded()
        wc.narrowWindowDidResize(live: true)
        #expect(nav.heldHeaderCounts != nil && !nav.headerHoldState.yielded)
        // The inspector's slide starts during the drag: one more reason.
        nav.holdHeaderClipping(true, for: .inspectorSlide)
        #expect(nav.headerHoldState.reasons == [.liveResize, .inspectorSlide])
        // Within the margin of the floor: free.
        w.setFrame(NSRect(x: -6000, y: -6000, width: floorWidth + WorkspaceWindowController.headerYieldMargin - 5, height: 880), display: false)
        w.contentView?.layoutSubtreeIfNeeded()
        wc.narrowWindowDidResize(live: true)
        #expect(nav.heldHeaderCounts == nil, "free near the floor")
        #expect(nav.headerHoldState.yielded)
        // The end of the resize: the slide's hold comes back.
        wc.noteLiveResizeEnd()
        #expect(nav.heldHeaderCounts != nil && nav.headerHoldState.reasons == [.inspectorSlide] && !nav.headerHoldState.yielded)
        nav.holdHeaderClipping(false, for: .inspectorSlide)
        #expect(nav.heldHeaderCounts == nil)
        w.setFrame(NSRect(x: -6000, y: -6000, width: 1400, height: 880), display: false)
        w.contentView?.layoutSubtreeIfNeeded()
        let after = B5FixCIUITests().headerState(nav)
        #expect(before.count == after.count)
        for (a, b) in zip(before, after) { #expect(a.0 == b.0 && a.2 == b.2 && a.3 == b.3, "\(a) → \(b)") }
    }

    /// Held rows let a live resize narrow the navigator once freed: with
    /// the inspector sliding (its pane may go to 1 point) the window reaches
    /// a width where the navigator must give up room, and gets it.
    @Test func freedRowsLetTheNavigatorNarrowInADrag() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try R8.project("b6-narrow", lines: 200)
        let wc = try R8.window(dir)
        defer { wc.window?.orderOut(nil) }
        let w = try #require(wc.window)
        let nav = wc.navigator
        // Hidden inspector; the navigator's rows held by a "slide".
        wc.inspectorItem.isCollapsed = true
        wc.updateMinimumWindowWidth()
        w.contentView?.layoutSubtreeIfNeeded()
        wc.noteLiveResizeStart()
        nav.holdHeaderClipping(true, for: .inspectorSlide)
        let natural = nav.view.fittingSize.width
        // A step past the floor in one go (290 + 1 + 300 = 591 → 520):
        // AppKit gives the editor its 300 and squeezes the navigator.
        w.setFrame(NSRect(x: -6000, y: -6000, width: 520, height: 880), display: false)
        w.contentView?.layoutSubtreeIfNeeded()
        wc.narrowWindowDidResize(live: true)
        #expect(nav.headerHoldState.yielded, "the rows are free once the editor is at its floor")
        w.contentView?.layoutSubtreeIfNeeded()
        print("B6 freed rows: window \(w.frame.width), navigator \(nav.view.frame.width) (held natural \(natural)), collapsed \(wc.navigatorItem.isCollapsed)")
        #expect(w.frame.width <= 521)
        wc.noteLiveResizeEnd()
        nav.holdHeaderClipping(false, for: .inspectorSlide)
    }

    // MARK: P-201: the live resize's frames (B6_PROFILE=1)

    nonisolated static let profiling = ProcessInfo.processInfo.environment["B6_PROFILE"] != nil

    /// Steps a window as a live drag does (5 points a frame: 1000 points in
    /// 2 s at 100 Hz) and times each frame's work: the frame set, the
    /// layout and the display. `B6_PROFILE=1`; `B6_PROFILE_HOLD=0` leaves
    /// the header rows free and `B6_PROFILE_LIVEFIT=0` fits the toolbar as
    /// before beta 6, to compare.
    @Test(.enabled(if: B6MotionUITests.profiling)) func liveResizeFrameCost() throws {
        let dir = try R8.project("b6-p201")
        let wc = try R8.window(dir)
        defer { wc.window?.orderOut(nil) }
        let w = try #require(wc.window)
        spin(0.3)
        let hold = ProcessInfo.processInfo.environment["B6_PROFILE_HOLD"] != "0"
        // B6_PROFILE_LIVEFIT=0: the fit as before beta 6 (every step from the first).
        let live = ProcessInfo.processInfo.environment["B6_PROFILE_LIVEFIT"] != "0"
        WorkspaceWindowController.liveToolbarFitOverride = live
        defer { WorkspaceWindowController.liveToolbarFitOverride = nil }
        // B6_PROFILE_LOOPS=n repeats the short drag (for a sampler).
        let loops = Int(ProcessInfo.processInfo.environment["B6_PROFILE_LOOPS"] ?? "") ?? 0
        let drags = [("1400 → 1100", 1400, 1100), ("1400 → 600", 1400, 600)] + Array(repeating: ("1400 → 1100 again", 1400, 1100), count: loops)
        for (label, from, to) in drags {
            w.setFrame(NSRect(x: -6000, y: -6000, width: CGFloat(from), height: 880), display: true)
            if wc.navigatorItem.isCollapsed { wc.navigatorItem.isCollapsed = false }
            w.contentView?.layoutSubtreeIfNeeded()
            w.displayIfNeeded()
            spin(0.2)
            if hold { wc.noteLiveResizeStart() }
            EditorBlurMotion.begin()
            var frames: [(set: Double, layout: Double, display: Double)] = []
            // A second fit at the same width, timed apart (the resize's own
            // fit runs inside the frame set): what the fit alone costs.
            var fits: [Double] = []
            for width in stride(from: from - 5, through: to, by: -5) {
                let t0 = CACurrentMediaTime()
                w.setFrame(NSRect(x: -6000, y: -6000, width: CGFloat(width), height: 880), display: false)
                wc.narrowWindowDidResize(live: true)
                let t1 = CACurrentMediaTime()
                w.contentView?.superview?.layoutSubtreeIfNeeded()
                let t2 = CACurrentMediaTime()
                w.displayIfNeeded()
                let t3 = CACurrentMediaTime()
                frames.append(((t1 - t0) * 1000, (t2 - t1) * 1000, (t3 - t2) * 1000))
                let f0 = CACurrentMediaTime()
                WorkspaceWindowController.fittingInResize = true
                wc.fitToolbar()
                WorkspaceWindowController.fittingInResize = false
                fits.append((CACurrentMediaTime() - f0) * 1000)
                RunLoop.main.run(until: Date())
            }
            EditorBlurMotion.end()
            if hold { wc.noteLiveResizeEnd() }
            func stats(_ v: [Double]) -> String {
                let s = v.sorted()
                return String(format: "median %.2f p90 %.2f max %.2f", s[s.count / 2], s[s.count * 9 / 10], s.last ?? 0)
            }
            print("B6 P-201 \(label) (hold \(hold), live fit \(live)): whole \(stats(frames.map { $0.set + $0.layout + $0.display })); set \(stats(frames.map(\.set))); layout \(stats(frames.map(\.layout))); display \(stats(frames.map(\.display))); a fit alone \(stats(fits))")
        }
    }

    /// P-201: the live resize's short fit lands on the same stage as the
    /// full fit (the editor modes folded or in "»", the scheme's glyphs,
    /// the items in "»") at every width of a drag, narrowing and widening.
    @Test func theLiveFitMatchesTheFullFit() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try R8.project("b6-livefit", lines: 200)
        let wc = try R8.window(dir)
        defer { wc.window?.orderOut(nil); WorkspaceWindowController.liveToolbarFitOverride = nil }
        let w = try #require(wc.window)
        wc.inspectorItem.isCollapsed = true
        wc.navigatorItem.isCollapsed = true
        wc.updateMinimumWindowWidth()
        func stage(_ f: ToolbarFit) -> String {
            "folded \(f.editorModesFolded) modes» \(f.editorModesInOverflow) glyphs \(f.schemeGlyphsOnly) forced \(f.forcedOverflow.sorted())"
        }
        var mismatches: [String] = []
        let widths = Array(stride(from: 1400, through: 450, by: -50)) + Array(stride(from: 500, through: 1400, by: 100))
        for width in widths {
            w.setFrame(NSRect(x: -6000, y: -6000, width: CGFloat(width), height: 880), display: false)
            WorkspaceWindowController.liveToolbarFitOverride = true
            wc.fitToolbar()
            let live = (stage(wc.toolbarFit), Set(wc.overflowedToolbarItems))
            WorkspaceWindowController.liveToolbarFitOverride = false
            wc.fitToolbar()
            let full = (stage(wc.toolbarFit), Set(wc.overflowedToolbarItems))
            if live.0 != full.0 || live.1 != full.1 { mismatches.append("\(width): live \(live) full \(full)") }
            // The drag goes on from the live fit's state.
            WorkspaceWindowController.liveToolbarFitOverride = true
            wc.fitToolbar()
        }
        #expect(mismatches.isEmpty, "\(mismatches)")
    }

    /// The editor modes fold into one pop-up below 1350 points with both
    /// areas shown (§2), and come back above it.
    @Test func theEditorModesFoldAt1350() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try R8.project("b6-fold", lines: 200)
        let wc = try R8.window(dir)
        defer { wc.window?.orderOut(nil) }
        let w = try #require(wc.window)
        func at(_ width: CGFloat) -> (folded: Bool, overflow: [String]) {
            w.setFrame(NSRect(x: -6000, y: -6000, width: width, height: 880), display: false)
            w.contentView?.superview?.layoutSubtreeIfNeeded()
            wc.fitToolbar()
            return (wc.editorModesAreFolded, wc.overflowedToolbarItems)
        }
        let wide = at(1400)
        #expect(!wide.folded && wide.overflow.isEmpty, "\(wide)")
        let folded = at(1325)
        #expect(folded.folded && folded.overflow.isEmpty, "\(folded)")
        #expect(wc.foldedEditorModesControl.menu?.items.dropFirst().map(\.title) == ["Canvas", "Assistant", "Code Review"])
        let back = at(1400)
        #expect(!back.folded, "\(back)")
        if ProcessInfo.processInfo.environment["B6_SHOTS"] != nil {
            for width in [1400, 1340, 1100] as [CGFloat] {
                _ = at(width)
                w.displayIfNeeded()
                if let v = w.contentView?.superview, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../.build-ide/b6-shots").standardizedFileURL
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("macos-toolbar-\(Int(width)).png"))
                }
            }
        }
    }

    // MARK: P-197: tooltips in any window

    /// A window that is not key follows the pointer through its tracker
    /// and shows Ycode's tooltip on the shared timing.
    @Test func aWindowThatIsNotKeyShowsTooltips() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let w = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: 300, height: 200), styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        defer { w.orderOut(nil) }
        let b = NSButton(title: "Go", target: nil, action: nil)
        b.frame = NSRect(x: 20, y: 20, width: 80, height: 30)
        b.toolTip = "Go somewhere"
        w.contentView?.addSubview(b)
        w.orderBack(nil)
        #expect(!w.isKeyWindow)
        let p = ToolTipPresenter()
        var clock = 0.0
        p.now = { clock }
        p.attach(to: w)
        p.attach(to: w)   // once
        let frame = try #require(w.contentView?.superview)
        let areas = frame.trackingAreas.filter { ($0.owner as? ToolTipTracker)?.presenter === p }
        #expect(areas.count == 1)
        let area = try #require(areas.first)
        #expect(area.options.contains(.mouseMoved) && area.options.contains(.activeInActiveApp) && area.options.contains(.inVisibleRect))
        let tracker = try #require(p.tracker(of: w))
        let at = b.convert(NSPoint(x: 40, y: 15), to: nil)
        let move = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: at, modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber,
                                                   context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        tracker.mouseMoved(with: move)
        clock = 1.5; p.tick(at: clock)
        #expect(p.shownText == nil)
        clock = 1.56; p.tick(at: clock)
        #expect(p.shownText == "Go somewhere" && p.shownOpacity == 1)
        // The pointer leaves the window: held, then the fade.
        let exit = try #require(NSEvent.enterExitEvent(with: .mouseExited, location: NSPoint(x: -5, y: -5), modifierFlags: [], timestamp: 0,
                                                       windowNumber: w.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
        clock = 2; tracker.mouseExited(with: exit)
        clock = 2.3; p.tick(at: clock)
        #expect(p.shownOpacity == 1)
        clock = 2.9; p.tick(at: clock)
        #expect(p.shownText == nil)
    }

    /// Installed at launch with no window, the presenter attaches to a
    /// window that becomes key later (Device Hub opened before any
    /// workspace) and to the windows already open.
    @Test func installedAtLaunchItFollowsLaterWindows() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let early = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: false)
        early.isReleasedWhenClosed = false
        early.orderBack(nil)
        defer { early.orderOut(nil) }
        let p = ToolTipPresenter()
        p.install(on: nil)
        #expect(p.isInstalled)
        #expect(p.tracker(of: early) != nil, "a window already open")
        let hub = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: 400, height: 300), styleMask: [.titled, .closable],
                           backing: .buffered, defer: false)
        hub.isReleasedWhenClosed = false
        defer { hub.orderOut(nil) }
        #expect(p.tracker(of: hub) == nil)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: hub)
        #expect(p.tracker(of: hub) != nil, "a window that became key")
        let behind = NSWindow(contentRect: NSRect(x: -6000, y: -6000, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        behind.isReleasedWhenClosed = false
        defer { behind.orderOut(nil) }
        NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: behind)
        #expect(p.tracker(of: behind) != nil, "a window shown behind the key window")
    }

    /// The app installs the shared presenter at launch.
    @Test func theAppInstallsTooltipsAtLaunch() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/YcodeUI/App/AppSupport.swift").standardizedFileURL, encoding: .utf8)
        let launch = try #require(source.range(of: "func applicationDidFinishLaunching"))
        let body = source[launch.upperBound...].prefix(900)
        #expect(body.contains("ToolTipPresenter.shared.install(on: nil)"))
    }
}
