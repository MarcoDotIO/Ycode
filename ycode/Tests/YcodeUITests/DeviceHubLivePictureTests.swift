import AppKit
import CYcodeTestOffscreen
import Foundation
import ImageIO
import Testing
@testable import YcodeDeviceModel
@testable import YcodeDeviceUI
@testable import YcodeIDECore
@testable import YcodeUI

private let worktree = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

/// The view-only live picture of a Mac simulator in Device Hub
/// (`specs/ide/device-hub.md` §I.19), offscreen with the guard on: a fake
/// simctl writes small JPEG files this test makes; the picture fills the
/// device's screen area in the frame (the same place a stopped device's
/// screen takes); the capsule says whether pictures arrive, or that no
/// viewer is installed; a click on the picture opens the viewer; polling
/// stops when the device is not shown, leaves Booted, the window hides or
/// closes, or the app is inactive for more than 10 s. Nothing is booted or
/// opened, and no real simctl runs. The canvas's picture goes to
/// `.build-ide/b6-shots/`.
@MainActor
@Suite(.serialized) struct DeviceHubLivePictureTests {
    typealias HubSimctl = DeviceHubSimctlTests

    /// A fake simctl binary: every screenshot is a JPEG in one colour.
    final class FakeLive: @unchecked Sendable {
        let lock = NSLock()
        var calls: [[String]] = []
        var failing = false
        var colour: (UInt8, UInt8, UInt8) = (52, 120, 246)

        var runner: SimctlLiveRunner {
            SimctlLiveRunner(resolve: { "/fake/simctl" }, run: { [self] _, args, _ in
                let (failing, colour): (Bool, (UInt8, UInt8, UInt8)) = lock.withLock {
                    calls.append(args)
                    return (self.failing, self.colour)
                }
                Thread.sleep(forTimeInterval: 0.03)
                if failing { return SimctlTimedResult(status: 164, output: "Unable to lookup in current state: Shutdown") }
                FileManager.default.createFile(atPath: args[args.count - 1], contents: FakeLive.jpeg(colour))
                return SimctlTimedResult(status: 0, output: "")
            })
        }
        var count: Int { lock.withLock { calls.count } }

        /// A 393 × 852 JPEG: `colour` with a lighter band across its top third
        /// (a stand-in screen this test draws).
        static func jpeg(_ c: (UInt8, UInt8, UInt8)) -> Data {
            let w = 393, h = 852
            var px = [UInt8](repeating: 255, count: w * h * 4)
            for y in 0..<h {
                for x in 0..<w {
                    let i = (y * w + x) * 4
                    let band = y < h / 3
                    px[i] = band ? 230 : c.0
                    px[i + 1] = band ? 236 : c.1
                    px[i + 2] = band ? 245 : c.2
                }
            }
            let image: CGImage? = px.withUnsafeMutableBytes { buf in
                CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
            }
            let out = NSMutableData()
            guard let image, let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return Data() }
            CGImageDestinationAddImage(dest, image, nil)
            CGImageDestinationFinalize(dest)
            return out as Data
        }
    }

    final class Clock {
        var t: TimeInterval = 1000
    }

    static let other = DeviceRow(name: "iPad Air 11-inch (M4)", identifier: "B5DE41CE-0000-4000-8000-0000000000AD", platform: "iOS",
                                 osVersion: "27.2", state: "Shutdown", model: "iPad Air 11-inch (M4)", isAvailable: true)

    /// A hub with the booted iPhone 17 and an iPad, simctl's commands, `open`
    /// and the viewer lookup faked, the live picture's simctl faked, the app
    /// active and a clock the test moves.
    func makeHub(_ t: TestDefaults, installed: Set<String> = ["com.apple.dt.Devices"]) throws
        -> (DevicesController, NSWindow, HubSimctl.Recorder, FakeLive, Clock) {
        try #require(YcodeOffscreenIsActive(), "the offscreen guard is not installed")
        _ = NSApplication.shared
        var r = HubSimctl.row
        r.state = "Booted"
        let hub = DevicesController(devices: [], simulators: [r, Self.other])
        hub.defaults = t.defaults
        let rec = HubSimctl.Recorder()
        let live = FakeLive()
        let clock = Clock()
        hub.livePicture.isAppActive = { true }
        hub.livePicture.now = { clock.t }
        hub.simctlControl = SimctlDeviceControl(simctl: YcodeIDECore.Simctl(run: { rec.run("simctl", $0) }), open: { rec.run("open", $0) },
                                                isInstalled: { installed.contains($0) }, liveRunner: live.runner)
        let w = hub.makeWindow()
        w.isExcludedFromWindowsMenu = true
        w.setFrameAutosaveName("")
        hub.splitView.autosaveName = nil
        w.appearance = NSAppearance(named: .darkAqua)
        w.setContentSize(NSSize(width: 1100, height: 800))
        w.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        w.orderBack(nil)
        w.contentView?.layoutSubtreeIfNeeded()
        select(hub, HubSimctl.udid)
        w.contentView?.layoutSubtreeIfNeeded()
        return (hub, w, rec, live, clock)
    }

    func select(_ hub: DevicesController, _ id: String) {
        hub.select(row: hub.rows.firstIndex { $0.identifier == id } ?? 0)
    }

    /// Runs the main run loop for a moment (a synchronous helper: the run
    /// loop may not be run directly from an async context).
    /// How long a wait for pictures may take, counted in time this test
    /// actually waits (a deadline, not a timing limit: each wait ends as
    /// soon as its condition holds).
    static let deadline: Double = 30
    /// The most one step of a wait counts. In the full suite other tests
    /// hold the main actor for tens of seconds (nested run loops); a stall
    /// counts as one step, so the deadline cannot run out while this test
    /// is not running, nor before the pictures queued behind it arrive.
    static let longestStep: Double = 0.1

    static func pump() { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }

    /// Waits, yielding the main actor: the pictures reach the hub through
    /// the main queue, which a nested run loop inside a test does not drain.
    func spin(_ seconds: Double, until done: () -> Bool = { false }) async -> Bool {
        var waited = 0.0
        while !done() {
            if waited > seconds { return false }
            let t0 = Date()
            Self.pump()
            try? await Task.sleep(nanoseconds: 10_000_000)
            waited += min(Date().timeIntervalSince(t0), Self.longestStep)
        }
        return true
    }

    /// What the live picture did (a failure's message).
    func state(_ hub: DevicesController, _ live: FakeLive) -> String {
        let lp = hub.livePicture
        return "polling \(lp.isPolling), stats \(String(describing: lp.poller?.stats)), fake calls \(live.count), shown \(lp.picturesShown), "
            + "canvas \(hub.canvas.stateDescription), window visible \(hub.view.window?.isVisible == true), hidden \(lp.hubHidden), "
            + "inactive since \(String(describing: lp.inactiveSince))"
    }

    func shot(_ v: NSView, _ name: String) {
        let dir = worktree.appendingPathComponent(".build-ide/b6-shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        v.layoutSubtreeIfNeeded()
        guard let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("mac-\(name).png"))
    }

    @Test func theLivePictureFillsTheDevicesScreenAndTheCapsuleSaysSo() async throws {
        let t = TestDefaults("hub-live-picture")
        defer { t.remove() }
        let (hub, w, rec, live, _) = try makeHub(t)
        defer { w.close() }
        let canvas = hub.canvas
        #expect(hub.livePicture.isPolling)
        #expect(await spin(Self.deadline) { canvas.elsewherePicture != nil && hub.livePicture.picturesShown >= 3 }, "\(state(hub, live))")
        let picture = try #require(canvas.elsewherePicture)
        #expect(picture.width == 393 && picture.height == 852)
        // The picture is the screen's content, in the frame's screen area.
        let screen = canvas.frameView.screen
        #expect(screen.image === picture)
        #expect(canvas.stateDescription == "elsewhere: \(DevicesController.simctlLiveText)")
        #expect(DevicesController.simctlLiveText == "Live picture \u{2014} use the simulator viewer to interact")
        let texts = try #require(canvas.elsewhereTexts)
        #expect(texts.title == "iPhone 17" && texts.action == "Show in Viewer")
        // The same geometry as the stopped device (and Ycode's own
        // simulators, whose frames come from the same geometry): the
        // screen's rectangle does not move when the picture comes.
        canvas.layoutSubtreeIfNeeded()
        let liveRect = screen.convert(screen.bounds, to: canvas)
        hub.setSimctlState(HubSimctl.udid, "Shutdown")
        canvas.layoutSubtreeIfNeeded()
        #expect(canvas.stateDescription == "stopped" && screen.image == nil)
        let stopped = screen.convert(screen.bounds, to: canvas)
        #expect(liveRect == stopped && liveRect.width > 150, "\(liveRect) \(stopped)")
        hub.setSimctlState(HubSimctl.udid, "Booted")
        #expect(await spin(Self.deadline) { canvas.elsewherePicture != nil && canvas.stateDescription == "elsewhere: \(DevicesController.simctlLiveText)" })
        // The controls keep their states: Screenshot acts, the others say the viewer has them.
        #expect(canvas.controls.button(for: .screenshot)?.toolTip == "Screenshot")
        #expect(canvas.controls.button(for: .home)?.toolTip == "Home. \(DevicesController.simctlRunningReason)")
        // The capsule still sits over the device, the controls under it.
        let capsule = try #require(canvas.elsewhereCapsule)
        #expect(capsule.frame.maxY < canvas.controls.frame.minY)
        // Nothing else ran through simctl's commands (the poll's list aside) and nothing opened.
        #expect(rec.actions.isEmpty)
        #expect(live.count >= 3)
        HubSimctl.expectNoAppleProductNames(hub)
        for text in [DevicesController.simctlLiveText, DevicesController.simctlNoViewerText] {
            #expect(!text.contains("Device Hub") && !text.contains("Xcode") && !text.contains("Simulator app"))
        }
        shot(w.contentView!, "hub-live-picture")
        shot(canvas, "hub-live-picture-canvas")
    }

    @Test func aClickOnThePictureOpensTheViewer() async throws {
        let t = TestDefaults("hub-live-click")
        defer { t.remove() }
        let (hub, w, rec, live, _) = try makeHub(t)
        defer { w.close() }
        #expect(await spin(Self.deadline) { hub.canvas.elsewherePicture != nil }, "\(state(hub, live))")
        let target = try #require(hub.canvas.elsewherePictureClickTarget)
        #expect(target.superview === hub.canvas.frameView.screen && target.frame == hub.canvas.frameView.screen.bounds)
        #expect(target.toolTip == "Show in Viewer" && target.accessibilityRole() == .button)
        // The mouse on the picture lands on it (not on the device): near its
        // top, clear of the capsule over the device's middle.
        let frameView = hub.canvas.frameView
        let point = NSPoint(x: target.bounds.midX, y: target.bounds.minY + 20)
        #expect(frameView.hitTest(try #require(frameView.superview).convert(point, from: target)) === target)
        target.click()
        _ = await spin(Self.deadline) { rec.actions.count == 1 }
        #expect(rec.actions == [HubSimctl.open])
    }

    @Test func theCapsulesTexts() async throws {
        let t = TestDefaults("hub-live-texts")
        defer { t.remove() }
        // No viewer: "Running without a viewer"; the picture still shows.
        do {
            let (hub, w, _, _, _) = try makeHub(t, installed: [])
            defer { w.close() }
            #expect(await spin(Self.deadline) { hub.canvas.elsewherePicture != nil && hub.livePicture.picturesShown >= 2 })
            #expect(hub.canvas.stateDescription == "elsewhere: Running without a viewer")
            #expect(DevicesController.simctlNoViewerText == "Running without a viewer")
            shot(hub.canvas, "hub-live-picture-no-viewer")
        }
        // A viewer: the live text while pictures arrive, the viewer's text when they stop.
        let (hub, w, _, live, clock) = try makeHub(t)
        defer { w.close() }
        #expect(await spin(Self.deadline) { hub.canvas.stateDescription == "elsewhere: \(DevicesController.simctlLiveText)" })
        live.lock.withLock { live.failing = true }
        _ = await spin(0.3)
        clock.t += SimctlLivePictureRule.pictureStaleLimit + 0.5
        hub.pollSimctl()
        #expect(hub.canvas.stateDescription == "elsewhere: Running in the simulator viewer")
        #expect(hub.canvas.elsewherePicture != nil, "the last picture stays")
        live.lock.withLock { live.failing = false }
        #expect(await spin(Self.deadline) { hub.canvas.stateDescription == "elsewhere: \(DevicesController.simctlLiveText)" })
    }

    @Test func pollingStopsWhenTheDeviceIsNotLookedAt() async throws {
        let t = TestDefaults("hub-live-stops")
        defer { t.remove() }
        let (hub, w, _, live, clock) = try makeHub(t)
        defer { w.close() }
        #expect(await spin(Self.deadline) { hub.livePicture.picturesShown > 0 }, "\(state(hub, live))")
        // Polling stopped: after the requests in flight, nothing more is asked.
        func expectStopped(_ why: String) async {
            #expect(!hub.livePicture.isPolling, "\(why)")
            // The requests in flight at the stop end first.
            #expect(await spin(Self.deadline) { (hub.livePicture.poller?.stats.inFlight ?? 0) == 0 }, "\(why)")
            let n = live.count
            _ = await spin(0.4)
            #expect(live.count == n, "\(why): nothing is asked")
        }
        // Another device selected.
        select(hub, Self.other.identifier)
        await expectStopped("another device")
        select(hub, HubSimctl.udid)
        #expect(hub.livePicture.isPolling)
        // The app inactive: polls for 10 s, then stops; active again, it polls.
        hub.livePicture.isAppActive = { false }
        hub.updateLivePicture()
        #expect(hub.livePicture.isPolling, "inactive just now")
        clock.t += SimctlLivePictureRule.inactiveLimit + 0.5
        hub.pollSimctl()
        await expectStopped("inactive for more than 10 s")
        hub.livePicture.isAppActive = { true }
        hub.updateLivePicture()
        #expect(hub.livePicture.isPolling)
        // The device leaves Booted.
        hub.setSimctlState(HubSimctl.udid, "Shutdown")
        await expectStopped("shut down")
        #expect(hub.canvas.stateDescription == "stopped" && hub.canvas.elsewherePicture == nil)
        hub.setSimctlState(HubSimctl.udid, "Booted")
        #expect(hub.livePicture.isPolling)
        // The window ordered out, then closed.
        w.orderOut(nil)
        await expectStopped("window hidden")
        w.orderBack(nil)
        _ = await spin(Self.deadline) { hub.livePicture.isPolling }
        #expect(hub.livePicture.isPolling, "shown again")
        w.close()
        await expectStopped("hub closed")
    }
}
