import AppKit
import QuartzCore
import YcodeIDECore

/// The flick's coast drawn on every display refresh (P-078,
/// `editor-depth-observed.md` §13; fix round 2). The editor applies each
/// momentum event's share itself (`EditorTopBounce`); applied at once, the
/// text moved only when an event arrived, every 19–24 ms, where the
/// reference draws a new position every 12–14 ms. With this, an event sets
/// where the text is going and a display link moves it there frame by frame
/// at the events' own speed, so a position is drawn on every refresh between
/// events and the coast still ends where the events end. An event that would
/// cross an edge, a new touch or a scroll of the system's ends it at once,
/// at its target.
///
/// One switch (`isEnabled`) turns it off: each event then moves the text at
/// once, as before.
@MainActor
final class EditorMomentumInterpolator: NSObject {
    /// The one switch.
    static var isEnabled = true
    /// Runs in a window off every display too (tests); otherwise only a
    /// window on a display interpolates (off screen nothing is drawn).
    static var runsOffscreen = false

    /// Where the text is going (the clip view's origin y); nil when idle.
    private(set) var target: CGFloat?
    /// The events' speed (points per second, unsigned).
    private var speed = 0.0
    private var lastEventTime: Double?
    /// The momentum's events have ended: stop once at the target.
    private var ending = false
    private var idleFrames = 0
    private weak var scrollView: NSScrollView?
    private var link: CADisplayLink?
    private var timer: Timer?
    /// Each moving frame's time and position (tests).
    private(set) var frames: [(time: CFTimeInterval, y: CGFloat)] = []

    var isRunning: Bool { target != nil }

    /// Whether `scrollView` interpolates now.
    static func applies(to scrollView: NSScrollView) -> Bool {
        guard isEnabled, let w = scrollView.window, w.isVisible else { return false }
        return runsOffscreen || (w.screen != nil && w.occlusionState.contains(.visible))
    }

    /// Where the text is (or is going), for the next event's delta.
    func base(in scrollView: NSScrollView) -> CGFloat { target ?? scrollView.contentView.bounds.minY }

    /// An event moved the target to `y` at `time` (event time).
    func move(to y: CGFloat, at time: Double, in scrollView: NSScrollView) {
        let from = base(in: scrollView)
        let delta = abs(Double(y - from))
        if let last = lastEventTime, time > last {
            let instant = delta / (time - last)
            speed = speed == 0 ? instant : 0.5 * speed + 0.5 * instant
        } else if speed == 0 {
            speed = delta * 60   // one event over a 60 Hz event interval
        }
        lastEventTime = time
        target = y
        ending = false
        idleFrames = 0
        self.scrollView = scrollView
        guard link == nil, timer == nil else { return }
        frames = []
        // The bars keep their blurred image through the coast, as through a
        // slide (`EditorBlurMotion`): rendering the text under them again
        // took about two thirds of each scroll frame (fix round 2's profile),
        // and the blur (σ 6 at 8.5–18 %) is not told apart while the text
        // moves under it. One render follows when the coast ends.
        if !holdsBars { holdsBars = true; EditorBlurMotion.begin() }
        // The first step now, not at the next refresh: the text follows
        // the momentum's first event in the frame being drawn.
        step(frame: 1.0 / 120, now: CACurrentMediaTime())
        start(scrollView)
    }

    /// The momentum's last event: the text finishes its way, then stops.
    func momentumEnded() {
        ending = true
        if target == nil { stop() }
    }

    /// Ends it now with the text at its target (a crossing, a new touch).
    func flush() {
        if let target, let sv = scrollView { set(target, in: sv) }
        stop()
    }

    private func start(_ scrollView: NSScrollView) {
        // A window on a display steps on its display link; off every display
        // (tests) no link fires, and a 120 Hz timer stands in for it.
        if let w = scrollView.window, w.screen != nil, w.occlusionState.contains(.visible) {
            let l = scrollView.displayLink(target: self, selector: #selector(frame(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        } else {
            let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.step(frame: 1.0 / 120, now: CACurrentMediaTime()) }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    /// Display-link callbacks (tests).
    private(set) var linkFrames = 0

    @objc private func frame(_ link: CADisplayLink) {
        linkFrames += 1
        step(frame: max(1.0 / 240, link.targetTimestamp - link.timestamp), now: link.targetTimestamp)
    }

    /// One refresh: towards the target at the events' speed, never past it;
    /// a fall behind of more than a few frames closes by a share of the gap.
    private func step(frame dt: Double, now: CFTimeInterval) {
        guard let target, let sv = scrollView else { return stop() }
        let y = sv.contentView.bounds.minY
        let gap = Double(target - y)
        if abs(gap) < 0.25 {
            if y != target { set(target, in: sv); frames.append((now, target)) }
            idleFrames += 1
            // Waiting for the next event; the momentum's end, or no event
            // for six frames, stops it.
            if ending || idleFrames > 6 { stop() }
            return
        }
        idleFrames = 0
        let move = min(abs(gap), max(speed * dt, abs(gap) * 0.35))
        let next = y + CGFloat(gap < 0 ? -move : move)
        set(next, in: sv)
        frames.append((now, next))
    }

    private func set(_ y: CGFloat, in scrollView: NSScrollView) {
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
        scrollView.reflectScrolledClipView(clip)
    }

    /// The bars' blur is held (`EditorBlurMotion`) while the coast runs.
    private var holdsBars = false

    private func stop() {
        if holdsBars { holdsBars = false; EditorBlurMotion.end() }
        link?.invalidate()
        link = nil
        timer?.invalidate()
        timer = nil
        target = nil
        speed = 0
        lastEventTime = nil
        ending = false
    }
}
