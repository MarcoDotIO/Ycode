import AppKit

/// The navigator's header rows give way below their natural width (P-024,
/// `letHeadersCompress`): their stacks resist clipping, and their controls
/// resist compression, below the usual priorities. AppKit re-solves those
/// weak constraints, and such a stack checks again for clipping and builds
/// its constraints anew, whenever the layout engine changes, which it does
/// on every frame of another area's motion even though the navigator does
/// not move: about 2 ms a frame on the owner's Mac (12 → 10 ms) and several
/// times that on the 3-core CI runner (B5-FIX-CI). While the navigator's
/// width does not change, the stacks and controls that are not giving way
/// hold at the usual priorities; their layout is the same, since they are
/// at or above their natural width.
///
/// Beta 6 holds them for every motion that leaves the navigator's width
/// alone: the inspector's slide, the debug area's slide and a live resize
/// of the window (`Reason`). A held row cannot narrow, so a live resize
/// that brings the editor near its 300-point floor, where the navigator
/// may have to give up room before it collapses, **yields** the hold until
/// the resize ends (`yieldHeaderHoldForResize`): the rows narrow with the
/// drag at once instead of holding the window until a slide ends.
@MainActor
final class NavigatorHeaderHold {
    /// What holds the rows; they are held while any reason is.
    enum Reason: Hashable, Sendable {
        case inspectorSlide, debugAreaSlide, liveResize
    }

    /// The stacks held, with the clipping resistance each had.
    var stacks: [(NSStackView, NSLayoutConstraint.Priority)] = []
    /// The views held, with the compression resistance each had.
    var views: [(NSView, NSLayoutConstraint.Priority)] = []
    var reasons: Set<Reason> = []
    /// A live resize needs the rows free until it ends.
    var yielded = false
    /// The priorities are raised now.
    var isHolding = false
}

extension NavigatorAreaController {
    /// Holds (true) or releases (false) the header rows that give way below
    /// their natural width, for `reason`. Holding twice for one reason
    /// holds once; the rows are free again when no reason is left.
    func holdHeaderClipping(_ hold: Bool, for reason: NavigatorHeaderHold.Reason = .inspectorSlide) {
        let h = headerHold
        if hold { h.reasons.insert(reason) } else { h.reasons.remove(reason) }
        applyHeaderHold()
    }

    /// A live resize may need the navigator narrower than its rows: they
    /// are free until it ends (the reasons stay).
    func yieldHeaderHoldForResize() {
        guard !headerHold.yielded else { return }
        headerHold.yielded = true
        applyHeaderHold()
    }

    /// The live resize ended: a hold that yielded to it comes back.
    func endHeaderHoldYield() {
        guard headerHold.yielded else { return }
        headerHold.yielded = false
        applyHeaderHold()
    }

    /// Raises or puts back the priorities for the reasons and the yield.
    private func applyHeaderHold() {
        let h = headerHold
        let hold = !h.reasons.isEmpty && !h.yielded
        guard hold != h.isHolding else { return }
        h.isHolding = hold
        guard hold else {
            for (stack, p) in h.stacks { stack.setClippingResistancePriority(p, for: .horizontal) }
            for (v, p) in h.views { v.setContentCompressionResistancePriority(p, for: .horizontal) }
            h.stacks = []
            h.views = []
            return
        }
        func walk(_ v: NSView) {
            // The rows' scroll views are not header rows.
            if v is NSScrollView { return }
            if let s = v as? NSStackView, s.orientation == .horizontal {
                let p = s.clippingResistancePriority(for: .horizontal)
                // A stack narrower than its content is giving way: leave it.
                if p < .required, s.bounds.width + 0.5 >= s.fittingSize.width {
                    h.stacks.append((s, p))
                    s.setClippingResistancePriority(.required, for: .horizontal)
                }
            }
            let natural = v.intrinsicContentSize.width
            let p = v.contentCompressionResistancePriority(for: .horizontal)
            // Only a view at or above its natural width (a compressed one
            // would grow).
            if p < .defaultHigh, natural != NSView.noIntrinsicMetric, v.frame.width + 0.5 >= natural {
                h.views.append((v, p))
                v.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
            }
            v.subviews.forEach(walk)
        }
        walk(view)
    }

    /// Whether the header rows are held now, and how many (tests).
    var heldHeaderCounts: (stacks: Int, views: Int)? {
        headerHold.isHolding ? (headerHold.stacks.count, headerHold.views.count) : nil
    }

    /// What holds the rows now, and whether a live resize has them free (tests).
    var headerHoldState: (reasons: Set<NavigatorHeaderHold.Reason>, yielded: Bool) {
        (headerHold.reasons, headerHold.yielded)
    }
}
