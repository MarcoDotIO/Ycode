import AppKit
import CYcodeTestOffscreen
import CoreGraphics
import Foundation
import QuartzCore
import Testing
@testable import YcodeIDECore
@testable import YcodeUI

/// B6-MOTION, fix round 2 (macOS, off screen): the flick's coast on every
/// refresh (P-078), measured from scroll events sent through the window.
@MainActor
@Suite(.serialized) struct B6MotionRound2UITests {
    typealias R8 = CouncilRound8MotionTests

    func spin(_ seconds: Double, until done: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() { RunLoop.main.run(until: Date().addingTimeInterval(0.001)) }
    }

    /// A trackpad scroll event at `p` (window coordinates) in `w`: point
    /// deltas, its gesture and momentum phases, `time` its timestamp.
    static func scroll(_ d: Double, phase: Int64, momentum: Int64, at time: Double, in w: NSWindow, point p: NSPoint) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(d.rounded()), wheel2: 0, wheel3: 0) else { return nil }
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: d)
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: d)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        // The window under the pointer and the point in global (top-left) coordinates.
        cg.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(w.windowNumber))
        cg.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(w.windowNumber))
        // NSEvent(cgEvent:) reads the location as global (top-left) and gives
        // the event no window; the window reads `locationInWindow`, which for
        // such an event is that location flipped: so the flipped point is `p`.
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        cg.location = CGPoint(x: p.x, y: primaryHeight - p.y)
        cg.timestamp = CGEventTimestamp(time * 1e9)
        return NSEvent(cgEvent: cg)
    }

    /// The flick: 8 gesture events of 15 points 8.3 ms apart, then 40
    /// momentum events 16.7 ms apart (the system's event rate) decaying with
    /// τ 0.33 s from 1800 points a second, then the momentum's end; each sent
    /// through the window at its time, the run loop turning between them.
    /// Returns the time of the momentum's first event.
    func flick(_ w: NSWindow, at p: NSPoint, scrollView: EditorScrollView) throws -> CFTimeInterval {
        var momentumThroughWindow = true
        let t0 = ProcessInfo.processInfo.systemUptime + 0.05
        var schedule: [(Double, Double, Int64, Int64)] = []
        for i in 0..<8 { schedule.append((t0 + Double(i) * 0.0083, -15, i == 0 ? 1 : 2, 0)) }
        let g = t0 + 8 * 0.0083
        schedule.append((g, 0, 4, 0))
        let tau = 0.33, dt = 1.0 / 60
        for i in 0..<40 {
            let a = Double(i) * dt
            let d = -1800 * tau * (exp(-a / tau) - exp(-(a + dt) / tau))
            schedule.append((g + 0.004 + a, d, 0, i == 0 ? 1 : 2))
        }
        schedule.append((g + 0.004 + 40 * dt, 0, 0, 3))
        for (time, d, phase, momentum) in schedule {
            while ProcessInfo.processInfo.systemUptime < time { RunLoop.main.run(until: Date().addingTimeInterval(0.0005)) }
            let e = try #require(Self.scroll(d, phase: phase, momentum: momentum, at: time, in: w, point: p))
            let seen = scrollView.topBounce.momentumEvents
            if momentum != 0, !momentumThroughWindow {
                // AppKit sends a gesture's momentum to the view the gesture
                // began in; a test window's synthesized gesture leaves it no
                // such target, so the momentum goes to that view as AppKit's
                // routing would (the gesture itself went through the window).
                scrollView.scrollWheel(with: e)
            } else {
                w.sendEvent(e)
                if momentum == 1, scrollView.topBounce.momentumEvents == seen { momentumThroughWindow = false; scrollView.scrollWheel(with: e) }
            }
        }
        print("B6 P-078: momentum through the window: \(momentumThroughWindow)")
        return g + 0.004
    }

    /// P-078 (`editor-depth-observed.md` §13): the coast draws a new position
    /// on (nearly) every refresh between the momentum's events, ends where
    /// the events end, and follows the momentum's first event at once.
    /// Measured from the interpolator's frames on the display link.
    @Test func theCoastDrawsEveryRefresh() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try R8.project("b6r2-flick")
        let wc = try R8.window(dir)
        let w = try #require(wc.window)
        let scroll = try #require(wc.editor.scrollView as? EditorScrollView)
        EditorMomentumInterpolator.runsOffscreen = true
        defer { EditorMomentumInterpolator.runsOffscreen = false; w.orderOut(nil) }
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 600))
        scroll.reflectScrolledClipView(clip)
        spin(0.2)
        let p = scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: nil)
        let start = clip.bounds.minY
        let first = try flick(w, at: p, scrollView: scroll)
        let interp = scroll.topBounce.interpolator
        print("B6 P-078 after the events: running \(interp.isRunning), target \(String(describing: interp.target)), frames \(interp.frames.count), at \(clip.bounds.minY - start), link frames \(interp.linkFrames)")
        spin(1.0) { !interp.isRunning }
        let frames = interp.frames
        let moved = clip.bounds.minY - start
        let applied = scroll.topBounce.appliedMomentum
        try #require(frames.count > 2, "the interpolator drew \(frames.count) frames; moved \(moved), applied \(applied)")
        let times = frames.map(\.time)
        let gaps = zip(times, times.dropFirst()).map { ($1 - $0) * 1000 }.sorted()
        let span = (times.last ?? 0) - (times.first ?? 0)
        let refresh = 1000.0 / 120
        let perRefresh = Double(frames.count - 1) / max(1, span * 1000 / refresh)
        let firstDelay = ((times.first ?? first) - first) * 1000
        print(String(format: "B6 P-078: %d positions over %.0f ms: median gap %.1f ms, %.2f per 120 Hz refresh; first frame %.1f ms after the momentum's first event; moved %.1f, momentum applied %.1f",
                     frames.count, span * 1000, gaps[gaps.count / 2], perRefresh, firstDelay, moved, applied))
        // A new position about every other refresh, as the reference (every
        // 12–14 ms, 0.45–0.58 per 120 Hz refresh); events alone gave one
        // every 19–24 ms. Limits scale with the machine (this window's full
        // redraw against the owner's Mac, `UIMachineFactor`).
        let factor = max(1, UIMachineFactor.factor(w, referenceMilliseconds: 9.0).factor)
        print(String(format: "B6 P-078: machine factor %.2f", factor))
        #expect(gaps[gaps.count / 2] < 17 * factor, "\(gaps)")
        #expect(perRefresh >= 0.45 / factor, "\(perRefresh)")
        // The coast ends where the events took it.
        // The gesture's first event moved it 15 itself (`followFirstEvent`).
        #expect(abs(moved - 15 - applied) < 1, "moved \(moved), applied \(applied)")
        #expect(firstDelay < 10, "first frame \(firstDelay) ms")
    }

    /// Fix round 3: the capture's input, round 11's main 04 (`FlickProfile.
    /// mainFlick`: 173 momentum events at 120 Hz from 39 points, the text
    /// 280 points below the top after its gesture), crosses the top about
    /// 124 ms in, so most of its coast is the spring past the edge
    /// (`EditorTopBounce`), not the interpolated coast. Every new position,
    /// coast and spring, is counted: a new one on about every other refresh
    /// or better, as the reference (0.45–0.58 per refresh).
    @Test func aFastFlickToTheTopDrawsEveryRefresh() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try R8.project("b6r3-main04")
        let wc = try R8.window(dir)
        let w = try #require(wc.window)
        let scroll = try #require(wc.editor.scrollView as? EditorScrollView)
        scroll.topBounce.profile = .retina
        EditorMomentumInterpolator.runsOffscreen = true
        defer { EditorMomentumInterpolator.runsOffscreen = false; w.orderOut(nil) }
        let clip = scroll.contentView
        let top = EditorTopBounce.top(of: scroll)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: top + 280))
        scroll.reflectScrolledClipView(clip)
        spin(0.2)
        let p = scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: nil)
        var changes: [CFTimeInterval] = []
        var lastY = clip.bounds.minY
        func note() {
            let y = clip.bounds.minY
            if y != lastY { changes.append(CACurrentMediaTime()); lastY = y }
        }
        // The gesture (no movement of its own off screen), then the momentum
        // at its logged times, each through the window (the momentum to the
        // gesture's view, as AppKit routes it: `flick(_:at:scrollView:)`).
        let t0 = ProcessInfo.processInfo.systemUptime + 0.05
        let gesture = [(t0, 0.0, Int64(1), Int64(0)), (t0 + 0.0083, 0, 2, 0), (t0 + 0.0166, 0, 4, 0)]
        let momentum = FlickProfile.mainFlick.enumerated().map { i, e in (t0 + 0.02 + e.time - FlickProfile.mainFlick[0].time, e.dy, Int64(0), Int64(i == 0 ? 1 : 2)) }
        let end = (t0 + 0.02 + (FlickProfile.mainFlick.last?.time ?? 0) - FlickProfile.mainFlick[0].time + 0.008, 0.0, Int64(0), Int64(3))
        for (time, d, phase, mom) in gesture + momentum + [end] {
            while ProcessInfo.processInfo.systemUptime < time {
                RunLoop.main.run(until: Date().addingTimeInterval(0.0005))
                note()
            }
            let e = try #require(Self.scroll(d, phase: phase, momentum: mom, at: time, in: w, point: p))
            if mom == 0 { w.sendEvent(e) } else { scroll.scrollWheel(with: e) }
            note()
        }
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline, scroll.topBounce.isRunning || scroll.topBounce.interpolator.isRunning {
            RunLoop.main.run(until: Date().addingTimeInterval(0.0005))
            note()
        }
        let gaps = zip(changes, changes.dropFirst()).map { ($1 - $0) * 1000 }.sorted()
        let span = ((changes.last ?? 0) - (changes.first ?? 0)) * 1000
        let perRefresh = Double(max(0, changes.count - 1)) / max(1, span / (1000.0 / 120))
        let springGaps = zip(scroll.topBounce.springFrames, scroll.topBounce.springFrames.dropFirst()).map { ($1 - $0) * 1000 }.sorted()
        print(String(format: "B6 P-078 main 04: %d new positions over %.0f ms: median gap %.1f ms, %.2f per 120 Hz refresh; spring frames %d, median %.1f ms; peak %.1f",
                     changes.count, span, gaps.isEmpty ? 0 : gaps[gaps.count / 2], perRefresh, springGaps.count + 1,
                     springGaps.isEmpty ? 0 : springGaps[springGaps.count / 2], scroll.topBounce.lastPeak))
        let factor = max(1, UIMachineFactor.factor(w, referenceMilliseconds: 9.0).factor)
        #expect(scroll.topBounce.lastPeak > 5, "the flick reached the top and stretched past it")
        #expect(!gaps.isEmpty && gaps[gaps.count / 2] < 17 * factor, "\(gaps)")
        #expect(perRefresh >= 0.45 / factor, "\(perRefresh)")
        #expect(abs(clip.bounds.minY - top) < 0.5)
    }

    /// What one scroll step costs (B6_PROFILE=1): the scroll, then the run
    /// loop's pass (layout and drawing) after it.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["B6_PROFILE"] != nil)) func aScrollStepsCost() throws {
        let dir = try R8.project("b6r2-step")
        let wc = try R8.window(dir)
        let w = try #require(wc.window)
        defer { w.orderOut(nil) }
        let scroll = try #require(wc.editor.scrollView as? EditorScrollView)
        let clip = scroll.contentView
        // B6_HOLD=1: the bars hold their blur, as during the interpolated coast.
        let hold = ProcessInfo.processInfo.environment["B6_HOLD"] != nil
        if hold { EditorBlurMotion.begin() }
        defer { if hold { EditorBlurMotion.end() } }
        var set: [Double] = [], pass: [Double] = []
        for i in 0..<(ProcessInfo.processInfo.environment["B6_STEPS"].flatMap { Int($0) } ?? 120) {
            let t0 = CACurrentMediaTime()
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 600 + CGFloat(i) * 9))
            scroll.reflectScrolledClipView(clip)
            let t1 = CACurrentMediaTime()
            RunLoop.main.run(until: Date())
            w.displayIfNeeded()
            let t2 = CACurrentMediaTime()
            set.append((t1 - t0) * 1000)
            pass.append((t2 - t1) * 1000)
        }
        func m(_ v: [Double]) -> String { let s = v.sorted(); return String(format: "median %.2f p90 %.2f", s[s.count / 2], s[s.count * 9 / 10]) }
        print("B6 P-078 scroll step (bars held \(hold)): scroll \(m(set)); layout and display \(m(pass))")
    }

    /// The switch off: each event moves the text at once (no frames of its own).
    @Test func theSwitchTurnsItOff() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try R8.project("b6r2-flick-off", lines: 400)
        let wc = try R8.window(dir)
        let w = try #require(wc.window)
        let scroll = try #require(wc.editor.scrollView as? EditorScrollView)
        EditorMomentumInterpolator.runsOffscreen = true
        EditorMomentumInterpolator.isEnabled = false
        defer {
            EditorMomentumInterpolator.runsOffscreen = false
            EditorMomentumInterpolator.isEnabled = true
            w.orderOut(nil)
        }
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: 600))
        scroll.reflectScrolledClipView(clip)
        let p = scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.midY), to: nil)
        _ = try flick(w, at: p, scrollView: scroll)
        spin(0.3)
        #expect(scroll.topBounce.interpolator.frames.isEmpty && !scroll.topBounce.interpolator.isRunning)
        #expect(scroll.topBounce.appliedMomentum > 0)
    }

    // MARK: P-024: the minimum width

    /// A live drag from 1400 to 400 with both areas shown: the navigator
    /// collapses first (the editor at 300, ≈ 852), the inspector narrows to
    /// 201.5 and collapses below ≈ 503, and the window stops at the
    /// toolbar's floor (≈ 410), Navigators, Run | Stop and the inspector
    /// toggle still in the toolbar and the rest in "»".
    @Test func aLiveDragReachesTheToolbarsFloor() throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try R8.project("b6r2-min", lines: 200)
        let wc = try R8.window(dir)
        let w = try #require(wc.window)
        defer { w.orderOut(nil) }
        wc.noteLiveResizeStart()
        var navigatorAt: CGFloat?, inspectorAt: CGFloat?
        var width: CGFloat = 1400
        while width >= w.minSize.width {
            w.setFrame(NSRect(x: -6000, y: -6000, width: width, height: 880), display: false)
            wc.narrowWindowDidResize(live: true)
            w.contentView?.layoutSubtreeIfNeeded()
            if wc.navigatorItem.isCollapsed { navigatorAt = navigatorAt ?? width }
            if wc.inspectorItem.isCollapsed { inspectorAt = inspectorAt ?? width }
            #expect(wc.editorArea.view.frame.width >= 299 || wc.inspectorItem.isCollapsed, "at \(width)")
            width -= 5
        }
        wc.noteLiveResizeEnd()
        spin(0.3)
        wc.fitToolbar()
        let entries = (w.toolbar?.items ?? []).filter { wc.overflowedToolbarItems.contains($0.itemIdentifier.rawValue) }
            .compactMap { $0.menuFormRepresentation?.title }
        print("B6 P-024: navigator collapsed at \(navigatorAt ?? -1), inspector at \(inspectorAt ?? -1), minimum \(w.frame.width) (minSize \(w.minSize.width)); » \(wc.overflowedToolbarItems) = \(entries)")
        #expect(navigatorAt.map { $0 > 800 && $0 < 860 } == true)
        #expect(inspectorAt.map { $0 > 480 && $0 < 505 } == true)
        #expect(navigatorAt ?? 0 > inspectorAt ?? 0, "the navigator first")
        #expect(abs(w.frame.width - 410) <= 6, "\(w.frame.width)")
        let visible = Set((w.toolbar?.visibleItems ?? []).map(\.itemIdentifier))
        #expect(visible.isSuperset(of: [WorkspaceWindowController.leftPanesID, WorkspaceWindowController.runID,
                                        WorkspaceWindowController.inspectorToggleID]), "\(visible)")
        #expect(Set(wc.overflowedToolbarItems).isSuperset(of: ["scheme", "addEditor", "editorOptions", "editorModes"]), "\(wc.overflowedToolbarItems)")
    }
}
