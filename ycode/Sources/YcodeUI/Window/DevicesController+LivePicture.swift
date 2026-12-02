import AppKit
import ImageIO
import YcodeDeviceUI
import YcodeIDECore

/// A view-only live picture of the Mac's simctl simulators in the hub's
/// canvas (`specs/ide/device-hub.md` §I.19): while a booted one is shown,
/// `SimctlLivePoller` polls its screen and each picture fills the device's
/// screen area in the frame. The status capsule keeps the device's name and
/// says whether pictures arrive ("Live picture — use the simulator viewer to
/// interact") or not ("Running in the simulator viewer"), or that no viewer
/// is installed ("Running without a viewer", the picture still shows). A
/// click on the picture is Show in Viewer. Touch, keys and the hardware
/// buttons stay in the viewer.
///
/// Polling stops when the device is not shown (another device selected,
/// several selected, the hub window hidden, closed or minimised, or the app
/// inactive for more than `SimctlLivePictureRule.inactiveLimit`) and when
/// the device leaves the Booted state.
@MainActor
public final class HubLivePicture {
    /// The poller of the device shown (kept while polling pauses, so the
    /// screens it learned stay known until the device's state changes).
    public private(set) var poller: SimctlLivePoller?
    /// The latest picture and its device.
    public private(set) var picture: CGImage?
    public private(set) var pictureDevice: String?
    public private(set) var lastPictureAt: TimeInterval?
    /// Pictures shown since the poller of this device started (tests, rate).
    public private(set) var picturesShown = 0
    /// A monotonic clock in seconds (tests inject one).
    public var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// Whether the app is active (tests inject it: a test run is never the active app).
    public var isAppActive: () -> Bool = { NSApp?.isActive ?? false }
    /// When the app became inactive (nil: active).
    public internal(set) var inactiveSince: TimeInterval?
    /// The hub's window was ordered out or closed (viewWillDisappear).
    var hubHidden = false
    private var appObservers: [NSObjectProtocol] = []
    private var windowObservers: [NSObjectProtocol] = []
    private weak var observedWindow: NSWindow?
    private var inactiveCheck: Timer?

    public init() {}

    /// The live picture polls now.
    public var isPolling: Bool { poller?.isRunning == true }

    /// Whether pictures of `udid` arrive (the latest is recent).
    public func picturesArrive(for udid: String) -> Bool {
        pictureDevice == udid && SimctlLivePictureRule.picturesArrive(lastPictureAt: lastPictureAt, now: now())
    }

    /// The latest picture of `udid` (nil: none yet).
    public func picture(for udid: String) -> CGImage? { pictureDevice == udid ? picture : nil }

    func poll(_ udid: String, runner: SimctlLiveRunner, shown: @escaping (CGImage) -> Void) {
        if poller?.udid != udid {
            poller?.stop()
            poller = nil
            forgetPicture()
        }
        if poller == nil {
            let box = PollerBox()
            box.shown = shown
            let p = SimctlLivePoller(udid: udid, runner: runner) { data in
                // Decoded here, off the main thread; shown on it.
                guard let image = HubLivePicture.decode(data) else { return }
                let sendable = SendableImage(image: image)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self = box.owner, let p = self.poller, p === box.poller, p.isRunning else { return }
                        self.picture = sendable.image
                        self.pictureDevice = udid
                        self.lastPictureAt = self.now()
                        self.picturesShown += 1
                        box.shown?(sendable.image)
                    }
                }
            }
            box.owner = self
            box.poller = p
            poller = p
        }
        poller?.start()
    }

    func stop() { poller?.stop() }

    /// The shown device's state changed: its screens are asked again and
    /// the old picture goes.
    func deviceStateChanged(_ udid: String) {
        guard poller?.udid == udid else { return }
        poller?.resetScreens()
        forgetPicture()
    }

    private func forgetPicture() {
        picture = nil
        pictureDevice = nil
        lastPictureAt = nil
        picturesShown = 0
    }

    /// The app's activation and the hub window's minimising and closing
    /// update `owner`'s live picture (once per window).
    func observe(window: NSWindow?, owner: DevicesController) {
        if appObservers.isEmpty {
            let nc = NotificationCenter.default
            appObservers = [
                nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self, weak owner] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.inactiveSince = self.now()
                        // The inactive limit is checked when it is over.
                        self.inactiveCheck?.invalidate()
                        self.inactiveCheck = Timer.scheduledTimer(withTimeInterval: SimctlLivePictureRule.inactiveLimit + 0.1, repeats: false) { _ in
                            MainActor.assumeIsolated { owner?.updateLivePicture() }
                        }
                    }
                },
                nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self, weak owner] _ in
                    MainActor.assumeIsolated {
                        self?.inactiveSince = nil
                        self?.inactiveCheck?.invalidate()
                        owner?.updateLivePicture()
                    }
                },
            ]
        }
        guard window !== observedWindow else { return }
        for o in windowObservers { NotificationCenter.default.removeObserver(o) }
        windowObservers = []
        observedWindow = window
        guard let window else { return }
        let nc = NotificationCenter.default
        for name in [NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification] {
            windowObservers.append(nc.addObserver(forName: name, object: window, queue: .main) { [weak self, weak owner] n in
                let closing = n.name == NSWindow.willCloseNotification
                MainActor.assumeIsolated {
                    if closing { self?.hubHidden = true }
                    owner?.updateLivePicture()
                }
            })
        }
    }

    /// The app's activity now, with the moment it became inactive (the
    /// first time this sees it inactive when no notification said so).
    func noteActivity() -> Bool {
        let active = isAppActive()
        if active { inactiveSince = nil } else if inactiveSince == nil { inactiveSince = now() }
        return active
    }

    /// A JPEG (or any picture ImageIO reads), decoded now.
    nonisolated static func decode(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    isolated deinit {
        poller?.stop()
        inactiveCheck?.invalidate()
        for o in appObservers + windowObservers { NotificationCenter.default.removeObserver(o) }
    }
}

/// The hub and its poller, for the poller's callback (weak: a stopped hub
/// goes). Read on the main thread only.
private final class PollerBox: @unchecked Sendable {
    weak var owner: HubLivePicture?
    weak var poller: SimctlLivePoller?
    var shown: ((CGImage) -> Void)?
}

/// A decoded picture handed to the main thread (CGImage is immutable).
private struct SendableImage: @unchecked Sendable {
    let image: CGImage
}

extension DevicesController {
    /// The capsule's second line while a Mac simulator's live picture arrives…
    public static let simctlLiveText = "Live picture \u{2014} use the simulator viewer to interact"
    /// …and while no simulator viewer is installed (the picture still shows).
    public static let simctlNoViewerText = "Running without a viewer"

    /// The capsule's second line for a booted Mac simulator (§I.19 rules 5, 6).
    func simctlRunningText(_ r: DeviceRow) -> String {
        guard simctlControl?.viewer != nil else { return Self.simctlNoViewerText }
        return livePicture.picturesArrive(for: r.identifier) ? Self.simctlLiveText : Self.simctlStateText("Booted")
    }

    /// Starts or stops the live picture for what the hub shows now (§I.19
    /// rule 4), and brings the capsule's text up to date.
    public func updateLivePicture() {
        let lp = livePicture
        guard isViewLoaded, let runner = simctlControl?.liveRunner else {
            lp.stop()
            return
        }
        let w = view.window
        lp.observe(window: w, owner: self)
        let r = selected
        let shown = multipleSelection.count <= 1 && r.map { isSimctlOperated($0) && !busyDevices.contains($0.identifier) } == true
        let active = lp.noteActivity()
        let rule = SimctlLivePictureRule(deviceShown: shown, booted: r?.state == "Booted", hubOpen: w != nil && !lp.hubHidden,
                                         windowVisible: w?.isVisible == true, windowMiniaturized: w?.isMiniaturized == true,
                                         appActive: active, inactiveSince: lp.inactiveSince, now: lp.now())
        if rule.shouldPoll, let r {
            lp.poll(r.identifier, runner: runner) { [weak self] image in self?.livePictureShown(image, r.identifier) }
        } else {
            lp.stop()
        }
        refreshLiveText()
    }

    /// A new picture of the device shown.
    private func livePictureShown(_ image: CGImage, _ udid: String) {
        guard selected?.identifier == udid, canvas.elsewhereTexts != nil else { return }
        canvas.setElsewherePicture(image)
        // The text changes when pictures start to arrive (not per picture:
        // the viewer lookup asks Launch Services).
        if canvas.elsewhereTexts?.detail == Self.simctlStateText("Booted") { refreshLiveText() }
    }

    /// The capsule's second line follows whether pictures arrive.
    func refreshLiveText() {
        guard let r = selected, isSimctlOperated(r), r.state == "Booted", canvas.elsewhereTexts != nil else { return }
        canvas.setElsewhereDetail(simctlRunningText(r))
    }

    /// The hub window is ordered out or closed: polling stops.
    func livePictureHubHidden(_ hidden: Bool) {
        livePicture.hubHidden = hidden
        if hidden { livePicture.stop() } else { updateLivePicture() }
    }
}
