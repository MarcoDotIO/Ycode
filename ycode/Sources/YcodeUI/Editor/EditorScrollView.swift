import AppKit
import QuartzCore
import YcodeIDECore

/// The source editor's scroll view. It applies a flick's momentum itself,
/// one to one up to the edge (`editor-area.md` I.1, row 176), and adds the
/// bounce of §D.4, E.1, H.1 and I.2 (rows 40, 70, 157, 177): when momentum
/// would carry the text past the top or the bottom, the text runs on and
/// springs back (`TopBounce`: about 120 points past the edge for the
/// council's flick, a few for a slow arrival, then a critically damped
/// return at ω 13.5 rad/s), instead of the system's short elastic stop. Everything else is the
/// system's; the text follows a gesture from its first event (no hold),
/// and the events queued behind one are applied with it, in one frame.
final class EditorScrollView: NSScrollView {
    let topBounce = EditorTopBounce()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        contentView = EditorClipView()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Until when the overlay scrollers are not flashed: from an inspector
    /// slide's start until shortly after its end (`editor-area.md` H.2,
    /// council row 158: nothing is redrawn after the motion; round 6 saw
    /// the scroll indicator repaint 70–90 ms after it). A scroll ends it.
    static var quietScrollersUntil: CFTimeInterval = 0
    /// How long after a slide's end the scrollers stay quiet.
    static let quietAfterSlide: CFTimeInterval = 0.5

    static var scrollersAreQuiet: Bool { CACurrentMediaTime() < quietScrollersUntil }

    override func flashScrollers() {
        guard !Self.scrollersAreQuiet else { return }
        super.flashScrollers()
    }

    /// Bumped by every scroll event (a pinned top line yields to the user).
    static var scrollGeneration = 0

    override func scrollWheel(with event: NSEvent) {
        Self.quietScrollersUntil = 0
        Self.scrollGeneration &+= 1
        (documentView as? SourceTextView)?.rowsState.motionAnchor = nil
        apply(event)
        // The scroll events already queued behind this one are applied
        // before the next frame is drawn (`editor-area.md` H.1, council
        // row 157: the gesture's pending deltas in the first frame the
        // content moves). One event per drawn frame let a burst reach the
        // top in four steps over 70 ms; the reference took one frame.
        var taken = 0
        while taken < Self.maximumCoalesced, let next = Self.nextQueuedEvent(self) {
            apply(next)
            taken += 1
        }
        coalescedEvents += taken
    }

    /// One scroll event: the bounce's, a line wheel's, or the system's.
    private func apply(_ event: NSEvent) {
        if topBounce.handle(event, in: self) { return }
        if scrollByLineWheel(event) { return }
        let before = contentView.bounds.origin
        super.scrollWheel(with: event)
        followFirstEvent(event, from: before)
    }

    /// The most queued events taken with one (a bound on the frame's work).
    static let maximumCoalesced = 256
    /// The events taken from the queue so far (tests).
    private(set) var coalescedEvents = 0

    /// The next queued scroll event for `view`, taken off the queue; nil
    /// when the next one is not a scroll event over it (it stays queued).
    /// Tests replace it to feed a burst.
    /// Only for an event AppKit is dispatching from its queue to a window
    /// on screen (a call with an event of one's own, as tests make, takes
    /// nothing from the queue).
    static var nextQueuedEvent: @MainActor (NSScrollView) -> NSEvent? = { view in
        guard let window = view.window, window.isVisible, window.occlusionState.contains(.visible),
              let current = NSApp.currentEvent, current.type == .scrollWheel, current.window === window else { return nil }
        let mode = RunLoop.current.currentMode ?? .default
        guard let peek = NSApp.nextEvent(matching: .scrollWheel, until: nil, inMode: mode, dequeue: false),
              peek.window === window, belongs(peek, to: view) else { return nil }
        return NSApp.nextEvent(matching: .scrollWheel, until: nil, inMode: mode, dequeue: true)
    }

    /// Whether `event` goes to `view`: a gesture's later events and its
    /// momentum follow the view the gesture began in; other events go to
    /// the view under the pointer.
    static func belongs(_ event: NSEvent, to view: NSView) -> Bool {
        let continuing = !event.momentumPhase.isEmpty || (!event.phase.isEmpty && !event.phase.contains(.began) && !event.phase.contains(.mayBegin))
        if continuing { return true }
        return view.bounds.contains(view.convert(event.locationInWindow, from: nil))
    }

    /// A gesture's first event moves the text by its own delta
    /// (`editor-area.md` E.1 item 1, checklist row 70: the content follows
    /// the gesture's first event, no hold). The system starts its gesture
    /// on it but leaves its delta out.
    func followFirstEvent(_ event: NSEvent, from before: NSPoint) {
        guard event.phase.contains(.began), event.momentumPhase.isEmpty, event.hasPreciseScrollingDeltas,
              contentView.bounds.origin == before else { return }
        let dy = event.scrollingDeltaY, dx = hasHorizontalScroller ? event.scrollingDeltaX : 0
        guard dx != 0 || dy != 0 else { return }
        let clip = contentView
        var origin = clip.bounds.origin
        origin.x -= dx
        origin.y += clip.isFlipped ? -dy : dy
        let kept = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin
        guard kept != clip.bounds.origin else { return }
        clip.scroll(to: kept)
        reflectScrolledClipView(clip)
    }

    /// Wheel events without precise deltas (a mouse wheel: line-based, no
    /// gesture phase) move the text by the points the event carries, 1:1,
    /// as a trackpad's phased scroll does (`editor-area.md` §D.3, checklist
    /// row 25: 600 of input moves 600). AppKit scaled them by its line
    /// scroll, about 1.75 times. Returns false for every other event.
    func scrollByLineWheel(_ event: NSEvent) -> Bool {
        guard let delta = Self.pointDelta(of: event) else { return false }
        let clip = contentView
        var origin = clip.bounds.origin
        origin.x -= delta.width
        origin.y += clip.isFlipped ? -delta.height : delta.height
        let kept = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin
        if kept != clip.bounds.origin {
            clip.scroll(to: kept)
            reflectScrolledClipView(clip)
        }
        return true
    }

    /// The point deltas of a line-based wheel event (nil for precise,
    /// phased or momentum events, which AppKit already applies 1:1).
    static func pointDelta(of event: NSEvent) -> CGSize? {
        guard event.type == .scrollWheel, !event.hasPreciseScrollingDeltas, event.phase.isEmpty, event.momentumPhase.isEmpty,
              let cg = event.cgEvent else { return nil }
        let dy = cg.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        let dx = cg.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        guard dx != 0 || dy != 0 else { return nil }
        return CGSize(width: dx, height: dy)
    }
}

/// The momentum and the bounce at both edges (`editor-area.md` H.1, I.1,
/// I.2; council rows 157, 176, 177). Every momentum-phase delta is applied
/// here one to one, until the momentum ends or an edge is reached: the
/// system's scroll view ended its own coasting early, whatever the events
/// still carried (X05 stopped 203.5 short of the top, X03 36.5 short of the
/// bottom). When a delta would carry the text past the top or the bottom,
/// the text runs on and springs back (`TopBounce`), and the rest of that
/// momentum is taken in; its end goes to the system once the text is back.
@MainActor
final class EditorTopBounce: NSObject {
    typealias Edge = EditorFlick.Edge
    private var tracker = TopBounce.VelocityTracker()
    private var gestureVelocity = 0.0
    /// The share of the momentum applied (round 8, row 205).
    private var momentumShare = EditorMomentum()
    /// The overscroll when the bounce took over.
    private var startOverscroll = 0.0
    /// The crossing velocity of the running spring (nil: none).
    private(set) var velocity: Double?
    /// The edge of the running (or last) bounce.
    private(set) var edge = Edge.top
    /// The spring's clock: the crossing, in display-link time.
    private var start: CFTimeInterval?
    private var link: CADisplayLink?
    /// Off screen (tests), a timer stands in for the display link.
    private var timer: Timer?
    private weak var scrollView: NSScrollView?
    /// The momentum after the crossing is swallowed until its end.
    private var swallowingMomentum = false
    private var heldEnd: NSEvent?
    /// The deepest overscroll of the last bounce, and each frame's
    /// overscroll (tests and measurement).
    private(set) var lastPeak: CGFloat = 0
    var onFrame: ((CGFloat) -> Void)?
    /// The momentum points applied so far in this gesture (tests).
    private(set) var appliedMomentum: CGFloat = 0
    /// Momentum-phase events seen (tests).
    private(set) var momentumEvents = 0
    /// The coast drawn every refresh (P-078, fix round 2;
    /// `EditorMomentumInterpolator.isEnabled` is its switch).
    let interpolator = EditorMomentumInterpolator()

    var isRunning: Bool { velocity != nil }

    /// The top of the document in the clip view's coordinates.
    static func top(of scrollView: NSScrollView) -> CGFloat { -scrollView.contentInsets.top }

    /// The bottom: the clip view's largest origin the system allows.
    static func bottom(of scrollView: NSScrollView) -> CGFloat {
        let clip = scrollView.contentView
        let saved = (clip as? EditorClipView)?.allowance
        (clip as? EditorClipView)?.allowance = nil
        defer { if let saved { (clip as? EditorClipView)?.allowance = saved } }
        let far = NSRect(origin: NSPoint(x: clip.bounds.minX, y: 1e9), size: clip.bounds.size)
        return max(top(of: scrollView), clip.constrainBoundsRect(far).minY)
    }

    /// Off: the system's own momentum and elastic stop (before/after measurements).
    var isEnabled = true

    /// The flick's profile (P-078): nil follows the window's display
    /// (`FlickProfile.forDisplay`); tests pin one.
    var profile: FlickProfile?
    /// The profile the running gesture uses.
    private(set) var activeProfile = FlickProfile.retina

    /// The profile for `scrollView`'s window.
    func resolvedProfile(_ scrollView: NSScrollView) -> FlickProfile {
        profile ?? FlickProfile.forDisplay(scale: Double(scrollView.window?.backingScaleFactor ?? 2))
    }

    /// Returns true when the event was used here (the system must not see it).
    func handle(_ event: NSEvent, in scrollView: NSScrollView) -> Bool {
        guard isEnabled else { return false }
        let momentum = event.momentumPhase
        if !momentum.isEmpty { momentumEvents += 1 }
        // A new touch ends the bounce where it is; the system takes over.
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            interpolator.flush()
            if isRunning { finish(at: nil) }
            swallowingMomentum = false
            heldEnd = nil
            appliedMomentum = 0
            tracker.reset()
            activeProfile = resolvedProfile(scrollView)
            momentumShare = EditorMomentum(profile: activeProfile)
        }
        if swallowingMomentum, !momentum.isEmpty {
            if momentum.contains(.ended) || momentum.contains(.cancelled) {
                swallowingMomentum = false
                if isRunning { heldEnd = event; return true }
                return false   // the system's own end, at the edge
            }
            return true
        }
        guard event.hasPreciseScrollingDeltas else { return false }
        let delta = Double(event.scrollingDeltaY)
        // The momentum's own velocity from its first event on; until it
        // has two, the gesture's.
        if momentum.contains(.began) {
            gestureVelocity = tracker.velocity
            tracker.reset()
            activeProfile = resolvedProfile(scrollView)
            momentumShare = EditorMomentum(profile: activeProfile)
        }
        tracker.add(delta, at: event.timestamp)
        if momentum.contains(.ended) || momentum.contains(.cancelled) { interpolator.momentumEnded() }
        guard momentum.contains(.began) || momentum.contains(.changed) else { return false }
        guard delta != 0 else { return true }
        // The momentum's share (row 205): a decaying gain on each delta,
        // then, below the stop speed, the rest taken in.
        let delivered = tracker.hasSample ? tracker.velocity : (gestureVelocity != 0 ? gestureVelocity : delta / 0.0167)
        guard let applied = momentumShare.applied(delta, at: event.timestamp, speed: delivered) else { return true }
        let clip = scrollView.contentView
        let top = Self.top(of: scrollView), bottom = Self.bottom(of: scrollView)
        // With the coast interpolated, the next delta adds to where the text
        // is going, not to where it has been drawn so far.
        let interpolating = EditorMomentumInterpolator.applies(to: scrollView)
        let base = interpolating ? interpolator.base(in: scrollView) : clip.bounds.minY
        let y = base - CGFloat(applied)
        let crossing: Edge? = applied > 0 && y < top ? .top : applied < 0 && y > bottom ? .bottom : nil
        if let crossing {
            // The bounce starts from where the events had taken the text.
            interpolator.flush()
            let measured = momentumShare.appliedSpeed(delivered, at: event.timestamp)
            let towards = crossing == .top ? measured : -measured
            let v = towards > 0 ? towards : abs(applied) / 0.0167
            let past = crossing == .top ? top - clip.bounds.minY : clip.bounds.minY - bottom
            appliedMomentum += abs(crossing == .top ? clip.bounds.minY - top : bottom - clip.bounds.minY)
            begin(edge: crossing, velocity: v, from: max(0, past), in: scrollView)
            return true
        }
        // Every momentum delta at its share (I.1, row 205), inside the document.
        let kept = min(max(y, min(top, base)), max(bottom, base))
        if interpolating {
            if kept != base {
                appliedMomentum += abs(kept - base)
                interpolator.move(to: kept, at: event.timestamp, in: scrollView)
            }
            return true
        }
        if kept != clip.bounds.minY {
            appliedMomentum += abs(kept - clip.bounds.minY)
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: kept))
            scrollView.reflectScrolledClipView(clip)
        }
        return true
    }

    /// Starts the bounce `overscroll` points past the top with `velocity`
    /// (points per second).
    func begin(velocity v: Double, from overscroll: CGFloat = 0, in scrollView: NSScrollView) {
        begin(edge: .top, velocity: v, from: overscroll, in: scrollView)
    }

    /// Starts the bounce `overscroll` points past `edge` with `velocity`
    /// (points per second, towards the edge).
    func begin(edge: Edge, velocity v: Double, from overscroll: CGFloat = 0, in scrollView: NSScrollView) {
        self.scrollView = scrollView
        self.edge = edge
        activeProfile = resolvedProfile(scrollView)
        let visible = Double(scrollView.contentView.bounds.height - scrollView.contentInsets.top - scrollView.contentInsets.bottom)
        velocity = TopBounce.effectiveVelocity(v, visibleHeight: visible, edge: edge, profile: activeProfile)
        startOverscroll = Double(overscroll)
        lastPeak = overscroll
        springFrames = []
        swallowingMomentum = true
        start = nil
        // The bars keep their blurred image through the spring, as through
        // the coast (fix round 3: a fast flick's coast is mostly this spring,
        // and re-rendering the text under the bars each frame held it to
        // about every 20 ms in the running app).
        if !holdsBars { holdsBars = true; EditorBlurMotion.begin() }
        set(overscroll: overscroll)
        link?.invalidate()
        timer?.invalidate()
        if scrollView.window?.isVisible == true, scrollView.window?.screen != nil {
            let l = scrollView.displayLink(target: self, selector: #selector(step(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        } else {
            let interval = 1.0 / 120
            let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.advance(to: CACurrentMediaTime(), frame: interval) }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    @objc private func step(_ link: CADisplayLink) {
        advance(to: link.targetTimestamp, frame: link.duration)
    }

    /// One frame at `now`; the crossing is one frame before the first.
    private func advance(to now: CFTimeInterval, frame: CFTimeInterval) {
        guard let v = velocity else { return }
        if start == nil { start = now - frame }
        let t = now - (start ?? now)
        let x = CGFloat(TopBounce.overscroll(from: startOverscroll, velocity: v, at: t, edge: edge, profile: activeProfile))
        if TopBounce.isAtRest(from: startOverscroll, velocity: v, at: t, edge: edge, profile: activeProfile) {
            finish(at: 0)
            return
        }
        lastPeak = max(lastPeak, x)
        springFrames.append(now)
        set(overscroll: x)
    }

    /// Ends the bounce: at `overscroll` (0: back at the edge), or where it is (nil).
    /// The bars' blur is held (`EditorBlurMotion`) while the spring runs.
    private var holdsBars = false
    /// Each spring frame's time (tests).
    private(set) var springFrames: [CFTimeInterval] = []

    private func finish(at overscroll: CGFloat?) {
        if holdsBars { holdsBars = false; EditorBlurMotion.end() }
        link?.invalidate()
        link = nil
        timer?.invalidate()
        timer = nil
        velocity = nil
        start = nil
        if let overscroll { set(overscroll: overscroll) }
        if let end = heldEnd, let scrollView {
            heldEnd = nil
            (scrollView as? EditorScrollView)?.superScrollWheel(end)
        }
    }

    /// Moves the text `x` points past the bounce's edge.
    private func set(overscroll x: CGFloat) {
        guard let scrollView else { return }
        let clip = scrollView.contentView
        let editorClip = clip as? EditorClipView
        editorClip?.allowance = nil
        let y = edge == .top ? Self.top(of: scrollView) - x : Self.bottom(of: scrollView) + x
        editorClip?.allowance = x > 0 ? (edge, x) : nil
        clip.setBoundsOrigin(NSPoint(x: clip.bounds.minX, y: y))
        scrollView.reflectScrolledClipView(clip)
        onFrame?(x)
    }
}

/// The editor's clip view: it lets the bounce hold the text past the top
/// or the bottom (the system's clip view keeps its bounds inside the
/// document).
final class EditorClipView: NSClipView {
    /// How far past which edge the bounds may go (nil: the system's rule).
    var allowance: (edge: EditorFlick.Edge, points: CGFloat)?

    /// How far past the top the bounds may go (0: the system's rule).
    var allowedOverscroll: CGFloat {
        get { allowance?.edge == .top ? allowance?.points ?? 0 : 0 }
        set { allowance = newValue > 0 ? (.top, newValue) : nil }
    }

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var r = super.constrainBoundsRect(proposedBounds)
        guard let a = allowance, a.points > 0 else { return r }
        if a.edge == .top, proposedBounds.minY < r.minY {
            r.origin.y = max(proposedBounds.minY, r.minY - a.points)
        } else if a.edge == .bottom, proposedBounds.minY > r.minY {
            r.origin.y = min(proposedBounds.minY, r.minY + a.points)
        }
        return r
    }
}

extension EditorScrollView {
    /// Hands an event to the system's handling.
    func superScrollWheel(_ event: NSEvent) { super.scrollWheel(with: event) }
}
