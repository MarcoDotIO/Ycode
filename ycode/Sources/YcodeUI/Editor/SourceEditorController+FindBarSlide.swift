import AppKit
import QuartzCore
import YcodeIDECore

/// The find bar's slide (P-079, `FindBarMetrics`): ⌘F grows the bar from
/// nothing to its height (+111 → +295 ms, ease-out), ⌥⌘F on a shown bar
/// adds the replace row (+76 → +259 ms), Escape or Done shrinks it to
/// nothing (+60 → +260 ms). The text below moves with it. The bar's rows
/// hang from its bottom edge, so they come out from under the jump bar.
/// The bar is out of the accessibility tree once it has closed (P-203).
/// With Reduce Motion the bar changes in one frame.
extension SourceEditorController {
    /// Tests: the slide's frames are stepped by hand (`findBarSlide.advance`)
    /// instead of by the display (nil = the display, or a timer off it).
    nonisolated(unsafe) static var findBarSlideManual = false
    /// Tests: Reduce Motion for the find bar (nil = the system's setting).
    nonisolated(unsafe) static var findBarReducesMotion: Bool?

    /// The running slide, if any.
    public var isFindBarSliding: Bool { findBarSlide.isRunning }

    /// Moves the bar to `height` (0 hides it) on the slide's curve.
    func slideFindBar(to height: CGFloat) {
        let from = findBarHeight.constant
        guard from != height || findBarSlide.isRunning else { return }
        let reduce = Self.findBarReducesMotion ?? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let curve = FindBarMetrics.curve(from: Double(findBarSlide.isRunning ? findBarSlide.target : from), to: Double(height))
        findBarSlide.cancel()
        if height > 0 { findBar.isHidden = false }
        // Off every display (offscreen tests that do not step it), there is
        // nothing to watch: one frame.
        let unseen = view.window?.screen == nil && !Self.findBarSlideManual
        guard !reduce, !unseen else { return setFindBarHeight(height, final: true) }
        findBarSlide.begin(curve: curve, from: from, to: height, press: CACurrentMediaTime()) { [weak self] h, done in
            self?.setFindBarHeight(h, final: done)
        }
        if !Self.findBarSlideManual { findBarSlide.start(on: view) }
    }

    private func setFindBarHeight(_ h: CGFloat, final: Bool) {
        findBarHeight.constant = h
        // Hidden, not only zero tall: out of the accessibility tree (P-203).
        if final, h == 0 { findBar.isHidden = true }
        view.needsLayout = true
    }
}

/// One slide of the find bar's height on a `Motion.Curve`.
@MainActor
public final class FindBarSlide: NSObject {
    private var clock: MotionClock?
    private var from: CGFloat = 0
    private(set) var target: CGFloat = 0
    private var apply: ((CGFloat, Bool) -> Void)?
    private var link: CADisplayLink?
    private var timer: Timer?
    public private(set) var isRunning = false
    /// Each frame's time from the press and the height (tests).
    public private(set) var frames: [(time: Double, height: CGFloat)] = []

    func begin(curve: Motion.Curve, from: CGFloat, to: CGFloat, press: Double, apply: @escaping (CGFloat, Bool) -> Void) {
        clock = MotionClock(curve: curve, press: press)
        self.from = from
        target = to
        self.apply = apply
        frames = []
        isRunning = true
    }

    /// Steps on the display when the view is on one, else on a 120 Hz timer.
    func start(on view: NSView) {
        if view.window?.screen != nil, view.window?.occlusionState.contains(.visible) == true {
            let l = view.displayLink(target: self, selector: #selector(step(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        } else {
            let t = Timer(timeInterval: Motion.frame, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.advance(to: CACurrentMediaTime()) }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    @objc private func step(_ l: CADisplayLink) { advance(to: l.targetTimestamp) }

    /// One frame at `time` (the media clock).
    public func advance(to time: Double) {
        guard isRunning, var c = clock else { return }
        let p = c.progress(at: time)
        clock = c
        let h = (from + (target - from) * CGFloat(p)).rounded()
        frames.append((time - c.press, h))
        let done = c.isFinished
        apply?(done ? target : h, done)
        if done { stop() }
    }

    /// Stops where it is (a newer slide takes over).
    func cancel() { if isRunning { stop() } }

    private func stop() {
        isRunning = false
        link?.invalidate()
        link = nil
        timer?.invalidate()
        timer = nil
    }
}
