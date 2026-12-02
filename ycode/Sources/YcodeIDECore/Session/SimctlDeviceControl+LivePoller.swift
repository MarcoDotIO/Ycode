#if canImport(ImageIO)
import CoreGraphics
import ImageIO
#endif
import Foundation

/// The live picture's simctl request (`specs/ide/device-hub.md` §I.19 rule 1):
/// a JPEG (the fastest and smallest type), of one screen when the device has
/// several, written to a file path (simctl takes `-` as a file name, not
/// standard output).
extension SimctlDeviceControl {
    public static func liveScreenshotArguments(_ udid: String, display: String?, to path: String) -> [String] {
        ["io", udid, "screenshot", "--type=jpeg"] + (display.map { ["--display=\($0)"] } ?? []) + [path]
    }
}

/// A view-only live picture of a booted Mac simulator
/// (`specs/ide/device-hub.md` §I.19): `simctl io <udid> screenshot
/// --type=jpeg` polled with `requestsInFlight` requests in flight, through
/// the simctl binary the runner resolved once.
///
/// - A device with several screens (iPhone Duo) makes simctl refuse and list
///   them; then each screen is asked once, and afterwards only the first lit
///   one is polled (lit: its picture is not entirely dark). The others are
///   asked again every `screenRecheckInterval`, so a screen that lights up
///   (the device opened) takes over.
/// - No request waits longer than `requestTimeout`; the runner kills its own
///   simctl process then. A screen that timed out is left out until
///   `resetScreens()` (the device's posture or state changed).
/// - Each picture is read from a file in a private temporary folder and the
///   file is deleted at once; the folder goes when polling stops.
///
/// The poller runs its requests on two threads of its own. `onPicture` is called
/// on one of them with the JPEG data of the screen shown.
public final class SimctlLivePoller: @unchecked Sendable {
    /// Requests in flight: two give about 2.4 pictures per second at about
    /// 0.7 s latency; more raise the rate a little and the latency a lot.
    public static let requestsInFlight = 2
    /// The longest a single request may take.
    public static let requestTimeout: TimeInterval = 2
    /// How often a screen that is not shown (dark, or not the first lit one)
    /// is asked again. Ycode decision.
    public static let screenRecheckInterval: TimeInterval = 5
    /// The pause after a request that failed for another reason (the device
    /// is shutting down, say), so a failing device is not asked flat out.
    /// Ycode decision.
    public static let failureBackoff: TimeInterval = 0.5

    public let udid: String
    private let runner: SimctlLiveRunner
    private let isDark: @Sendable (Data) -> Bool
    private let now: @Sendable () -> TimeInterval
    private let onPicture: @Sendable (Data) -> Void
    private let folder: URL

    private let lock = NSLock()
    private var running = false
    private var generation = 0
    private var loopsAlive = 0
    private var serial = 0
    /// The screens simctl listed (nil: one screen, or not known yet).
    private var screens: [SimctlDeviceControl.SimctlDisplay]?
    private var timedOutScreens: Set<String> = []
    private var lit: [String: Bool] = [:]
    private var lastAsked: [String: TimeInterval] = [:]
    private var asking: [String: Int] = [:]
    private var counts = Counts()

    /// What the poller has done (tests, the debug status).
    public struct Counts: Equatable, Sendable {
        public var requests = 0
        public var pictures = 0
        public var timeouts = 0
        public var failures = 0
        public var mostInFlight = 0
        var inFlight = 0
    }

    /// `isDark`: whether a picture is entirely dark (a screen that is off);
    /// `now`: a monotonic clock in seconds (tests inject one).
    public init(udid: String, runner: SimctlLiveRunner,
                isDark: @escaping @Sendable (Data) -> Bool = SimctlLivePoller.pictureIsDark,
                now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
                onPicture: @escaping @Sendable (Data) -> Void) {
        self.udid = udid
        self.runner = runner
        self.isDark = isDark
        self.now = now
        self.onPicture = onPicture
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ycode-live-\(UUID().uuidString)", isDirectory: true)
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    // MARK: State

    public var isRunning: Bool { lock.withLock { running } }
    public var stats: Counts { lock.withLock { counts } }
    /// The screens simctl listed (empty: one screen, or not known yet).
    public var screenIDs: [String] { lock.withLock { screens?.map(\.id) ?? [] } }
    /// Screens left out after a timeout.
    public var leftOutScreens: Set<String> { lock.withLock { timedOutScreens } }
    /// The screen whose pictures are delivered (nil: the device's only one).
    public var shownScreen: String? { lock.withLock { chosenScreen()?.id } }

    // MARK: Start and stop

    /// Starts polling (nothing when it already polls). It returns at once:
    /// simctl's path is resolved by the loops, off the caller's thread (the
    /// first lookup runs `xcrun`); when it cannot be found nothing is asked.
    public func start() {
        let gen: Int = lock.withLock {
            guard !running else { return -1 }
            running = true
            generation += 1
            loopsAlive += Self.requestsInFlight
            return generation
        }
        guard gen >= 0 else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Each loop blocks on its requests for its whole life, so each has a
        // thread of its own rather than one of Dispatch's shared workers
        // (a busy app, or a test run, could leave none free for it).
        for i in 0..<Self.requestsInFlight {
            let t = Thread { [self] in loop(gen) }
            t.name = "Ycode live picture \(i + 1)"
            t.qualityOfService = .userInitiated
            t.start()
        }
    }

    /// Stops polling. Requests in flight end by themselves (within
    /// `requestTimeout`); their pictures are dropped.
    public func stop() {
        lock.withLock {
            guard running else { return }
            running = false
            generation += 1
            if loopsAlive == 0 { try? FileManager.default.removeItem(at: folder) }
        }
    }

    /// The device's posture or state changed: every screen is asked again,
    /// those that timed out included.
    public func resetScreens() {
        let restart: Bool = lock.withLock {
            screens = nil
            timedOutScreens = []
            lit = [:]
            lastAsked = [:]
            // Loops that ended for want of a screen start again.
            return running && loopsAlive == 0
        }
        if restart {
            lock.withLock { running = false }
            start()
        }
    }

    // MARK: The requests

    private struct Job {
        var display: String?
        var serial: Int
    }

    private func loop(_ gen: Int) {
        // Resolved here, not in `start()` (the hub's main thread); a stop
        // meanwhile is seen by `nextJob`'s generation check.
        let path = runner.simctlPath()
        while let path, let job = nextJob(gen) {
            let file = folder.appendingPathComponent("\(job.serial).jpeg").path
            let r = runner.run(path, SimctlDeviceControl.liveScreenshotArguments(udid, display: job.display, to: file), Self.requestTimeout)
            let data = r.status == 0 && !r.timedOut ? FileManager.default.contents(atPath: file) : nil
            try? FileManager.default.removeItem(atPath: file)
            let dark = job.display != nil && data.map(isDark) == true
            switch finish(job, gen, r, data, dark: dark) {
            case .deliver(let d): onPicture(d)
            case .next: break
            case .pause: Thread.sleep(forTimeInterval: Self.failureBackoff)
            }
        }
        if path == nil { lock.withLock { loopEnded() } }
        loopEndedForTesting?()
    }

    /// Called by a loop that ended (tests: between its last request and its
    /// thread's end).
    var loopEndedForTesting: (@Sendable () -> Void)? {
        get { lock.withLock { endedHook } }
        set { lock.withLock { endedHook = newValue } }
    }
    private var endedHook: (@Sendable () -> Void)?

    /// A loop ends (under the lock): counted in the same step that decided
    /// it, so `resetScreens()` never sees a loop that has chosen to end as
    /// still alive.
    private func loopEnded() {
        loopsAlive -= 1
        if loopsAlive == 0, !running { try? FileManager.default.removeItem(at: folder) }
    }

    private func nextJob(_ gen: Int) -> Job? {
        lock.withLock {
            guard running, gen == generation else {
                loopEnded()
                return nil
            }
            serial += 1
            var display: String?
            if screens != nil {
                guard let d = screenToAsk() else {
                    loopEnded()
                    return nil
                }
                display = d
                asking[d, default: 0] += 1
                lastAsked[d] = now()
            }
            counts.requests += 1
            counts.inFlight += 1
            counts.mostInFlight = max(counts.mostInFlight, counts.inFlight)
            return Job(display: display, serial: serial)
        }
    }

    /// Screens not left out, in simctl's order.
    private var usableScreens: [SimctlDeviceControl.SimctlDisplay] {
        (screens ?? []).filter { !timedOutScreens.contains($0.id) }
    }

    /// The first lit screen (not known yet counts as lit), else the first
    /// usable one: a device whose screens are all dark shows the first's.
    private func chosenScreen() -> SimctlDeviceControl.SimctlDisplay? {
        let usable = usableScreens
        return usable.first { lit[$0.id] != false } ?? usable.first
    }

    /// A screen not shown that is due for a check (never asked, or asked
    /// `screenRecheckInterval` ago) and not being asked now; else the shown one.
    private func screenToAsk() -> String? {
        guard let shown = chosenScreen() else { return nil }
        let t = now()
        if let due = usableScreens.first(where: { s in
            s.id != shown.id && asking[s.id, default: 0] == 0 && lastAsked[s.id].map { t - $0 >= Self.screenRecheckInterval } ?? true
        }) { return due.id }
        return shown.id
    }

    private enum Outcome {
        case deliver(Data)
        case next
        case pause
    }

    private func finish(_ job: Job, _ gen: Int, _ r: SimctlTimedResult, _ data: Data?, dark: Bool) -> Outcome {
        lock.withLock {
            counts.inFlight -= 1
            if let d = job.display { asking[d, default: 1] -= 1 }
            guard gen == generation else { return .next }
            if r.timedOut {
                counts.timeouts += 1
                // A screen that does not answer is left out (rule 3); a
                // device's only screen is asked again.
                if let d = job.display { timedOutScreens.insert(d) }
                return .next
            }
            if let data {
                guard let d = job.display else {
                    counts.pictures += 1
                    return .deliver(data)
                }
                lit[d] = !dark
                guard chosenScreen()?.id == d else { return .next }
                counts.pictures += 1
                return .deliver(data)
            }
            let listed = SimctlDeviceControl.displays(inScreenshotRefusal: r.output)
            if !listed.isEmpty {
                if screens?.map(\.id) != listed.map(\.id) { screens = listed }
                return .next
            }
            counts.failures += 1
            return .pause
        }
    }

    /// Whether a picture is entirely dark: every pixel of a small thumbnail
    /// at most 16 of 255 in red, green and blue (JPEG's black is not always
    /// exactly 0). A picture that cannot be read is not dark.
    public static let pictureIsDark: @Sendable (Data) -> Bool = { data in
        #if canImport(ImageIO)
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                       kCGImageSourceThumbnailMaxPixelSize: 48] as CFDictionary) else { return false }
        let w = image.width, h = image.height
        guard w > 0, h > 0 else { return false }
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return false }
        var i = 0
        while i < pixels.count {
            if pixels[i] > 16 || pixels[i + 1] > 16 || pixels[i + 2] > 16 { return false }
            i += 4
        }
        return true
        #else
        return false
        #endif
    }
}

/// When the live picture polls (`specs/ide/device-hub.md` §I.19 rule 4):
/// only while the device is shown and booted, the hub open, its window
/// visible and not minimised, and the app active or inactive for no more
/// than `inactiveLimit`. Nothing polls a device the user is not looking at.
public struct SimctlLivePictureRule: Equatable, Sendable {
    /// How long the app may be inactive before polling stops.
    public static let inactiveLimit: TimeInterval = 10
    /// Pictures "arrive" while the latest is at most this old (the capsule's
    /// text). Ycode decision: above the request timeout with room for one
    /// slow answer.
    public static let pictureStaleLimit: TimeInterval = 3

    /// The device is selected alone and the canvas shows it (not busy).
    public var deviceShown = false
    public var booted = false
    /// The hub's window is open (not closed or ordered out).
    public var hubOpen = false
    public var windowVisible = false
    public var windowMiniaturized = false
    public var appActive = false
    /// When the app last became inactive (nil: active), on the same clock as `now`.
    public var inactiveSince: TimeInterval?
    public var now: TimeInterval = 0

    public init(deviceShown: Bool = false, booted: Bool = false, hubOpen: Bool = false, windowVisible: Bool = false,
                windowMiniaturized: Bool = false, appActive: Bool = false, inactiveSince: TimeInterval? = nil, now: TimeInterval = 0) {
        self.deviceShown = deviceShown
        self.booted = booted
        self.hubOpen = hubOpen
        self.windowVisible = windowVisible
        self.windowMiniaturized = windowMiniaturized
        self.appActive = appActive
        self.inactiveSince = inactiveSince
        self.now = now
    }

    public var shouldPoll: Bool {
        guard deviceShown, booted, hubOpen, windowVisible, !windowMiniaturized else { return false }
        if appActive { return true }
        guard let since = inactiveSince else { return true }
        return now - since <= Self.inactiveLimit
    }

    /// Whether a picture taken at `pictureAt` still counts as arriving at `now`.
    public static func picturesArrive(lastPictureAt: TimeInterval?, now: TimeInterval) -> Bool {
        guard let t = lastPictureAt else { return false }
        return now - t <= pictureStaleLimit
    }
}
