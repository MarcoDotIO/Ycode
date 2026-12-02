import AppKit
import CYcodeTestOffscreen
import Foundation
import QuartzCore
import Testing
@testable import YcodeIDECore
@testable import YcodeUI

/// B6-MOTION, fix round 1 (macOS, off screen, real events through
/// `NSApp.sendEvent` and `NSWindow.sendEvent`): bug 6, the navigator hidden
/// with ⌘0 and shown with the toolbar's Navigators half comes back at its
/// width, with Run | Stop still in the toolbar.
@MainActor
@Suite(.serialized) struct B6MotionFixUITests {
    typealias R8 = CouncilRound8MotionTests

    func spin(_ seconds: Double, until done: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    }

    /// Steps a running navigator slide to its end, as a display would.
    func finish(_ wc: WorkspaceWindowController) {
        let s = wc.navigatorSlide
        guard s.running, let press = s.clock?.press else { return }
        // The run loop turns between frames, as on a display: what the
        // frames schedule (the toolbar's fit, its state) runs mid-slide.
        for ms in stride(from: 0.0, through: 700, by: 8.3) where s.running {
            s.advance(to: press + ms / 1000)
            RunLoop.main.run(until: Date().addingTimeInterval(0.002))
        }
        spin(0.2)
    }

    /// ⌘0. The key goes through `NSApp.sendEvent` first; under the offscreen
    /// guard the app is never active, so no window is key and AppKit's
    /// menu dispatch has no responder chain to send the item's action to.
    /// When the key did not reach the window, the View menu's ⌘0 item (found
    /// by its key equivalent in the app's real menu) sends its action to the
    /// window's controller, as AppKit does for a key window.
    /// The app's menu bar (built as the app builds it; the test process
    /// keeps its own menu bar).
    static let menuBar = MainMenu.make()

    func commandZero(_ w: NSWindow, _ wc: WorkspaceWindowController, key: String = "0", keyCode: UInt16 = 29) throws {
        let e = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: w.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                                              isARepeat: false, keyCode: keyCode))
        let before = (wc.navigatorItem.isCollapsed, wc.navigator.showsCodingAssistant)
        NSApp.sendEvent(e)
        guard NSApp.keyWindow !== w, (wc.navigatorItem.isCollapsed, wc.navigator.showsCodingAssistant) == before else { return }
        func find(_ m: NSMenu?) -> NSMenuItem? {
            for i in m?.items ?? [] {
                if i.keyEquivalent == key, i.keyEquivalentModifierMask == .command { return i }
                if let f = find(i.submenu) { return f }
            }
            return nil
        }
        let item = try #require(find(NSApp.mainMenu ?? Self.menuBar), "the menu bar has a ⌘\(key) item")
        NSApp.sendAction(try #require(item.action), to: wc, from: item)
    }

    /// The toolbar's Navigators half, clicked. The point is hit-tested
    /// through the window's frame view (it must land on the control). A
    /// mouse-down sent to a window of a test process that is never active
    /// (the offscreen guard) ends the process in AppKit's activation path,
    /// so the segment is chosen as the control's mouse-up chooses it:
    /// selected, then its action sent by the control to its target.
    func clickNavigatorsHalf(_ wc: WorkspaceWindowController, _ w: NSWindow) throws {
        let c = wc.leftPanesControl
        let p = c.convert(NSPoint(x: c.bounds.width * 0.25, y: c.bounds.midY), to: nil)
        let frameView = try #require(w.contentView?.superview)
        #expect(frameView.hitTest(frameView.superview.map { $0.convert(p, from: nil) } ?? p) === c, "the click lands on the Navigators half")
        #expect(ToolTipPresenter.segment(of: c, atX: c.convert(p, from: nil).x) == 0)
        c.setSelected(!c.isSelected(forSegment: 0), forSegment: 0)
        c.sendAction(c.action, to: c.target)
    }

    func run(_ commandZeros: Int, _ tag: String, showWithCommandOne: Bool = false) throws {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        let dir = try R8.project("b6fix-nav-\(tag)", lines: 200)
        let wc = try R8.window(dir)
        let w = try #require(wc.window)
        PaneSlide.offscreen = true
        defer {
            PaneSlide.offscreen = false
            print("B6 fix bug 6 (\(tag)): teardown")
            w.orderOut(nil)
            print("B6 fix bug 6 (\(tag)): torn down")
        }
        spin(0.3)
        wc.fitToolbar()
        let width = wc.navigator.view.frame.width
        #expect(abs(width - 290) <= 1, "navigator \(width)")
        #expect(!wc.overflowedToolbarItems.contains("run"))
        var trace = ["start \(width)"]
        for _ in 0..<commandZeros {
            try commandZero(w, wc)
            finish(wc)
            trace.append("⌘0: collapsed \(wc.navigatorItem.isCollapsed) assistant \(wc.navigator.showsCodingAssistant) width \(wc.navigator.view.frame.width)")
        }
        if showWithCommandOne {
            // View ▸ Navigators ▸ Project (⌘1): the navigator comes back at once.
            try commandZero(w, wc, key: "1", keyCode: 18)
        } else {
            try clickNavigatorsHalf(wc, w)
        }
        finish(wc)
        spin(0.5)
        let after = wc.navigator.view.frame.width
        trace.append("shown: collapsed \(wc.navigatorItem.isCollapsed) assistant \(wc.navigator.showsCodingAssistant) width \(after); overflow \(wc.overflowedToolbarItems)")
        print("B6 fix bug 6 (\(tag)): " + trace.joined(separator: " | ") + " | slide frames \(wc.navigatorSlide.frames.count)")
        #expect(!wc.navigatorItem.isCollapsed && !wc.navigator.showsCodingAssistant, "\(trace)")
        #expect(abs(after - width) <= 1, "\(trace)")
        #expect(!wc.overflowedToolbarItems.contains("run"), "\(trace)")
        #expect(!wc.overflowedToolbarItems.contains("leftPanes"), "\(trace)")
        print("B6 fix bug 6 (\(tag)): checked")
    }

    /// ⌘0 shows the Coding Assistant in the area; the Navigators half
    /// brings the navigators back in it.
    @Test func commandZeroThenTheNavigatorsHalf() throws { try run(1, "once") }

    /// ⌘0 twice hides the area; the Navigators half shows it again.
    @Test func commandZeroTwiceThenTheNavigatorsHalf() throws { try run(2, "twice") }

    /// ⌘0 twice hides the area with its slide; ⌘1 (no slide: AppKit opens
    /// the pane at the width it remembers from its collapse) shows it again.
    @Test func commandZeroTwiceThenCommandOne() throws { try run(2, "twice-cmd1", showWithCommandOne: true) }
}
