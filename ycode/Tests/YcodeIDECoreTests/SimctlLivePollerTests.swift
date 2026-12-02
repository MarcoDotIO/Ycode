#if canImport(ImageIO)
import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import YcodeIDECore

/// The live picture of a Mac simulator (`specs/ide/device-hub.md` §I.19):
/// JPEG screenshots through the simctl binary resolved once, two requests
/// in flight, a 2-second limit per request with the screen that timed out
/// left out until the device's state changes, only the first lit screen
/// shown, and the stop conditions. The fake simctl writes small JPEG files
/// this test makes itself; nothing is booted and no real simctl runs.
@Suite(.serialized) struct SimctlLivePollerTests {
    static let udid = "C0FFEE00-0000-4000-8000-00000000B6B6"
    /// simctl's refusal on a three-screen device: the first line's form is
    /// the one observed (§I above); the screens are this test's own.
    static let refusal = """
    Cannot choose between 3 displays. Specify one with --display:
    --display=1  LCD (primary) 1398x2034
    --display=2  Second 640x480
    --display=3  Inner 2007x2853
    An error was encountered processing the command (domain=NSPOSIXErrorDomain, code=22):
    Invalid argument
    """

    /// A JPEG of 30 × 20 pixels in one grey level (0: black).
    static func jpeg(grey: UInt8) -> Data {
        let w = 30, h = 20
        var px = [UInt8](repeating: grey, count: w * h * 4)
        for i in stride(from: 3, to: px.count, by: 4) { px[i] = 255 }
        let image: CGImage? = px.withUnsafeMutableBytes { buf in
            CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        }
        let out = NSMutableData()
        guard let image, let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
        return out as Data
    }

    /// A fake simctl binary. `screens`: nil answers the plain request with a
    /// picture (one screen); otherwise the plain request is refused with
    /// `refusal` and `--display=<id>` answers with `screens[id]` (a grey
    /// level; missing: it times out, as the real one does after 60 s).
    final class FakeSimctl: @unchecked Sendable {
        let lock = NSLock()
        var calls: [[String]] = []
        var timeouts: [TimeInterval] = []
        var durations: [TimeInterval] = []
        var delay: TimeInterval = 0.02
        var screens: [String: UInt8]?
        var failing = false
        var resolves = 0
        var inFlight = 0
        var mostInFlight = 0

        var runner: SimctlLiveRunner {
            SimctlLiveRunner(resolve: { [self] in lock.withLock { resolves += 1 }; return "/fake/simctl" },
                             run: { [self] path, args, timeout in run(path, args, timeout) })
        }

        func run(_ path: String, _ args: [String], _ timeout: TimeInterval) -> SimctlTimedResult {
            let start = ProcessInfo.processInfo.systemUptime
            let (delay, screens, failing): (TimeInterval, [String: UInt8]?, Bool) = lock.withLock {
                calls.append(args)
                timeouts.append(timeout)
                inFlight += 1
                mostInFlight = max(mostInFlight, inFlight)
                return (self.delay, self.screens, self.failing)
            }
            defer {
                lock.withLock {
                    inFlight -= 1
                    durations.append(ProcessInfo.processInfo.systemUptime - start)
                }
            }
            Thread.sleep(forTimeInterval: delay)
            if failing { return SimctlTimedResult(status: 164, output: "Unable to lookup in current state: Shutdown") }
            let file = args[args.count - 1]
            guard let screens else {
                FileManager.default.createFile(atPath: file, contents: SimctlLivePollerTests.jpeg(grey: 128))
                return SimctlTimedResult(status: 0, output: "Wrote screenshot to: \(file)")
            }
            guard let display = args.first(where: { $0.hasPrefix("--display=") }) else {
                return SimctlTimedResult(status: 22, output: SimctlLivePollerTests.refusal)
            }
            guard let grey = screens[String(display.dropFirst("--display=".count))] else {
                return SimctlTimedResult(status: -1, output: "", timedOut: true)
            }
            FileManager.default.createFile(atPath: file, contents: SimctlLivePollerTests.jpeg(grey: grey))
            return SimctlTimedResult(status: 0, output: "Wrote screenshot to: \(file)")
        }

        var recorded: [[String]] { lock.withLock { calls } }
        func asked(_ display: String) -> Int { recorded.filter { $0.contains("--display=\(display)") }.count }
    }

    /// The pictures a poller delivered, with their grey level.
    final class Received: @unchecked Sendable {
        let lock = NSLock()
        var greys: [UInt8] = []
        func add(_ d: Data) {
            guard let src = CGImageSourceCreateWithData(d as CFData, nil), let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return }
            // The first pixel's red, drawn into a known layout.
            var px = [UInt8](repeating: 0, count: 4)
            px.withUnsafeMutableBytes { buf in
                CGContext(data: buf.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(img, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            lock.withLock { greys.append(px[0]) }
        }
        var count: Int { lock.withLock { greys.count } }
        var all: [UInt8] { lock.withLock { greys } }
    }

    /// A clock the test moves.
    final class Clock: @unchecked Sendable {
        let lock = NSLock()
        var t: TimeInterval = 100
        func now() -> TimeInterval { lock.withLock { t } }
        func advance(_ s: TimeInterval) { lock.withLock { t += s } }
    }

    func wait(_ seconds: TimeInterval, until done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !done() {
            if Date() > end { return false }
            Thread.sleep(forTimeInterval: 0.01)
        }
        return true
    }

    @Test func theRequestIsAJPEGOfOneScreenIntoAFile() {
        #expect(SimctlDeviceControl.liveScreenshotArguments(Self.udid, display: nil, to: "/t/1.jpeg")
                == ["io", Self.udid, "screenshot", "--type=jpeg", "/t/1.jpeg"])
        #expect(SimctlDeviceControl.liveScreenshotArguments(Self.udid, display: "3", to: "/t/2.jpeg")
                == ["io", Self.udid, "screenshot", "--type=jpeg", "--display=3", "/t/2.jpeg"])
        #expect(SimctlLivePoller.requestsInFlight == 2 && SimctlLivePoller.requestTimeout == 2 && SimctlLivePictureRule.inactiveLimit == 10)
    }

    @Test func twoRequestsInFlightTheRateAndTheBinaryResolvedOnce() throws {
        let fake = FakeSimctl()
        fake.delay = 0.1
        let got = Received()
        let poller = SimctlLivePoller(udid: Self.udid, runner: fake.runner) { got.add($0) }
        let start = ProcessInfo.processInfo.systemUptime
        poller.start()
        poller.start()
        Thread.sleep(forTimeInterval: 2)
        let pictures = got.count
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        poller.stop()
        #expect(wait(2) { fake.lock.withLock { fake.inFlight == 0 } })
        // Exactly two at once, never more (a second start does not add loops).
        #expect(fake.mostInFlight == 2 && poller.stats.mostInFlight == 2)
        // About two pictures per request time: twice the rate of one at a time.
        let perRequest = fake.lock.withLock { fake.durations.reduce(0, +) / Double(max(1, fake.durations.count)) }
        let rate = Double(pictures) / elapsed
        print("SimctlLivePollerTests: \(pictures) pictures in \(String(format: "%.2f", elapsed)) s = \(String(format: "%.1f", rate)) per second, "
              + "\(String(format: "%.0f", perRequest * 1000)) ms per request, ideal \(String(format: "%.1f", 2 / perRequest))")
        #expect(rate >= 1.5 / perRequest, "rate \(rate), \(perRequest) s per request")
        // Every request had the 2-second limit and asked for a JPEG into a private file.
        #expect(Set(fake.timeouts) == [2])
        #expect(fake.recorded.allSatisfy { $0.prefix(4) == ["io", Self.udid, "screenshot", "--type=jpeg"] && $0.last?.hasSuffix(".jpeg") == true })
        let folder = try #require(fake.recorded.first?.last.map { URL(fileURLWithPath: $0).deletingLastPathComponent() })
        #expect(folder.lastPathComponent.hasPrefix("ycode-live-"))
        // simctl's path was looked up once for all those requests, and once
        // for any number of pollers sharing a runner (the hub's is shared).
        #expect(fake.resolves == 1)
        let runner = fake.runner
        let a = SimctlLivePoller(udid: Self.udid, runner: runner) { _ in }
        let b = SimctlLivePoller(udid: Self.udid, runner: runner) { _ in }
        a.start()
        b.start()
        a.stop()
        b.stop()
        a.start()
        a.stop()
        #expect(fake.resolves == 2)
        // The pictures' files are gone, and the folder once polling stopped.
        #expect(wait(3) { !FileManager.default.fileExists(atPath: folder.path) })
    }

    @Test func aScreenThatTimesOutIsLeftOutAndOnlyTheFirstLitScreenIsShown() {
        let fake = FakeSimctl()
        // Screen 1 dark (a closed device's inner screen, say), 2 never answers, 3 lit.
        fake.screens = ["1": 0, "3": 200]
        let clock = Clock()
        let got = Received()
        let poller = SimctlLivePoller(udid: Self.udid, runner: fake.runner, now: { clock.now() }) { got.add($0) }
        poller.start()
        #expect(wait(5) { got.count >= 8 })
        // The refusal's list was read; 2 timed out once and was left out.
        #expect(poller.screenIDs == ["1", "2", "3"])
        #expect(poller.leftOutScreens == ["2"] && fake.asked("2") == 1)
        #expect(poller.stats.timeouts == 1)
        // Only screen 3's pictures arrive; dark 1 is not asked again while the clock stands still.
        #expect(poller.shownScreen == "3")
        #expect(got.all.allSatisfy { $0 > 150 }, "\(got.all)")
        // Screen 1 was the one shown until its first answer, so both
        // requests may have asked it; dark, it is not asked again.
        let dark = fake.asked("1")
        #expect(dark >= 1 && dark <= SimctlLivePoller.requestsInFlight)
        Thread.sleep(forTimeInterval: 0.3)
        #expect(fake.asked("1") == dark)
        // After the recheck interval the dark screen is asked again (once).
        clock.advance(SimctlLivePoller.screenRecheckInterval + 0.1)
        #expect(wait(3) { fake.asked("1") == dark + 1 })
        Thread.sleep(forTimeInterval: 0.3)
        #expect(fake.asked("1") == dark + 1 && fake.asked("2") == 1)
        // The device's state changed: every screen is asked again; 1 lights up and takes over.
        fake.lock.withLock { fake.screens = ["1": 90, "2": 60, "3": 200] }
        poller.resetScreens()
        #expect(wait(5) { got.all.suffix(3).allSatisfy { $0 > 70 && $0 < 110 } && got.count > 12 })
        #expect(poller.leftOutScreens.isEmpty && poller.shownScreen == "1" && fake.asked("2") >= 2)
        poller.stop()
    }

    @Test func whenEveryScreenTimesOutPollingEndsUntilTheStateChanges() {
        let fake = FakeSimctl()
        fake.screens = [:]
        let got = Received()
        let poller = SimctlLivePoller(udid: Self.udid, runner: fake.runner) { got.add($0) }
        poller.start()
        #expect(wait(5) { poller.leftOutScreens.count == 3 })
        Thread.sleep(forTimeInterval: 0.3)
        let calls = fake.recorded.count
        Thread.sleep(forTimeInterval: 0.3)
        #expect(fake.recorded.count == calls, "nothing is asked while every screen is left out")
        fake.lock.withLock { fake.screens = ["3": 200] }
        poller.resetScreens()
        #expect(wait(5) { got.count >= 2 })
        poller.stop()
    }

    /// Review S2: `start()` is called on the hub's main thread, and the
    /// first lookup of simctl's path runs `xcrun`. It returns at once; the
    /// path is resolved on the poller's own threads, and a stop during the
    /// lookup means nothing is asked.
    @Test func startReturnsAtOnceAndSimctlIsResolvedOnThePollersThreads() {
        final class Seen: @unchecked Sendable {
            let lock = NSLock()
            var threads: [String] = []
        }
        let fake = FakeSimctl()
        let seen = Seen()
        let slow = SimctlLiveRunner(resolve: {
            seen.lock.withLock { seen.threads.append(Thread.current.name ?? "") }
            Thread.sleep(forTimeInterval: 1)
            return "/fake/simctl"
        }, run: { path, args, timeout in fake.run(path, args, timeout) })
        let got = Received()
        let poller = SimctlLivePoller(udid: Self.udid, runner: slow) { got.add($0) }
        let t0 = ProcessInfo.processInfo.systemUptime
        poller.start()
        let took = ProcessInfo.processInfo.systemUptime - t0
        #expect(took < 0.3, "start() took \(took) s")
        #expect(wait(5) { got.count >= 2 })
        poller.stop()
        #expect(seen.lock.withLock { seen.threads.allSatisfy { $0.hasPrefix("Ycode live picture") } && !seen.threads.isEmpty },
                "\(seen.lock.withLock { seen.threads })")
        // A stop while the path is being looked up: nothing is asked.
        let fake2 = FakeSimctl()
        let slow2 = SimctlLiveRunner(resolve: { Thread.sleep(forTimeInterval: 0.5); return "/fake/simctl" },
                                     run: { path, args, timeout in fake2.run(path, args, timeout) })
        let other = SimctlLivePoller(udid: Self.udid, runner: slow2) { _ in }
        other.start()
        other.stop()
        Thread.sleep(forTimeInterval: 1)
        #expect(fake2.recorded.isEmpty)
    }

    /// Review S6: a reset while both loops are ending (every screen left
    /// out) starts polling again. The reset comes from the second loop's
    /// end, after both decided to end and before either thread is gone.
    @Test func aResetWhileTheLoopsEndStartsPollingAgain() {
        final class Ends: @unchecked Sendable {
            let lock = NSLock()
            var count = 0
        }
        let fake = FakeSimctl()
        fake.screens = [:]
        let got = Received()
        let ends = Ends()
        let poller = SimctlLivePoller(udid: Self.udid, runner: fake.runner) { got.add($0) }
        poller.loopEndedForTesting = { [weak poller] in
            guard ends.lock.withLock({ ends.count += 1; return ends.count }) == 2 else { return }
            // The device's state changed: a screen answers now.
            fake.lock.withLock { fake.screens = ["3": 200] }
            poller?.resetScreens()
        }
        poller.start()
        #expect(wait(8) { got.count >= 2 }, "polling started again: \(poller.stats)")
        poller.stop()
    }

    @Test func stoppingEndsTheRequestsAndDropsThoseInFlight() {
        let fake = FakeSimctl()
        fake.delay = 0.2
        let got = Received()
        let poller = SimctlLivePoller(udid: Self.udid, runner: fake.runner) { got.add($0) }
        poller.start()
        #expect(wait(2) { fake.lock.withLock { fake.inFlight == 2 } })
        poller.stop()
        #expect(!poller.isRunning)
        #expect(wait(2) { fake.lock.withLock { fake.inFlight == 0 } })
        let calls = fake.recorded.count
        Thread.sleep(forTimeInterval: 0.4)
        #expect(fake.recorded.count == calls && calls == 2, "no request after the stop")
        #expect(got.count == 0, "the pictures in flight at the stop are dropped")
    }

    @Test func aFailingDeviceIsAskedAfterAPause() {
        let fake = FakeSimctl()
        fake.failing = true
        fake.delay = 0
        let poller = SimctlLivePoller(udid: Self.udid, runner: fake.runner) { _ in }
        poller.start()
        Thread.sleep(forTimeInterval: 1.2)
        poller.stop()
        // Two loops, each pausing 0.5 s after a failure: about 6 requests, not hundreds.
        #expect(fake.recorded.count <= 8 && poller.stats.failures >= 2, "\(fake.recorded.count)")
    }

    @Test func darkPicturesAreTold() {
        #expect(SimctlLivePoller.pictureIsDark(Self.jpeg(grey: 0)))
        #expect(SimctlLivePoller.pictureIsDark(Self.jpeg(grey: 10)))
        #expect(!SimctlLivePoller.pictureIsDark(Self.jpeg(grey: 60)))
        #expect(!SimctlLivePoller.pictureIsDark(Data("not a picture".utf8)))
    }

    @Test func theRealRunnerKillsItsOwnProcessAfterTheTimeout() {
        // A stand-in program, not simctl: `sleep` that would outlast the limit.
        let start = ProcessInfo.processInfo.systemUptime
        let r = SimctlLiveRunner.timedProcess("/bin/sleep", ["30"], 0.4)
        let elapsed = ProcessInfo.processInfo.systemUptime - start
        #expect(r.timedOut && r.pid > 0)
        #expect(elapsed < 2, "\(elapsed)")
        #expect(kill(r.pid, 0) == -1, "the process is gone")
        let ok = SimctlLiveRunner.timedProcess("/bin/echo", ["picture"], 2)
        #expect(!ok.timedOut && ok.status == 0 && ok.output == "picture\n")
        let missing = SimctlLiveRunner.timedProcess("/nonexistent/simctl", [], 2)
        #expect(missing.status == 127)
    }

    @Test func theStopConditions() {
        let on = SimctlLivePictureRule(deviceShown: true, booted: true, hubOpen: true, windowVisible: true, appActive: true, now: 50)
        #expect(on.shouldPoll)
        var r = on
        r.deviceShown = false
        #expect(!r.shouldPoll, "another device selected")
        r = on
        r.booted = false
        #expect(!r.shouldPoll, "the device left Booted")
        r = on
        r.hubOpen = false
        #expect(!r.shouldPoll, "the hub closed")
        r = on
        r.windowVisible = false
        #expect(!r.shouldPoll, "the window hidden")
        r = on
        r.windowMiniaturized = true
        #expect(!r.shouldPoll, "the window minimised")
        // Inactive: polls up to 10 s, stops after.
        r = on
        r.appActive = false
        r.inactiveSince = 40
        #expect(r.shouldPoll, "inactive for 10 s")
        r.now = 50.01
        #expect(!r.shouldPoll, "inactive for more than 10 s")
        // Pictures arrive while the latest is at most 3 s old.
        #expect(SimctlLivePictureRule.picturesArrive(lastPictureAt: 10, now: 13))
        #expect(!SimctlLivePictureRule.picturesArrive(lastPictureAt: 10, now: 13.1))
        #expect(!SimctlLivePictureRule.picturesArrive(lastPictureAt: nil, now: 13))
    }
}
#endif
