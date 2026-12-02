import Foundation
#if OPENVIEWS_RENAMED
import OpenViewsCore
#else
import SwiftUICore
#endif

// Where a popover goes (B6-OPENVIEWS piece 4: popovers kept inside the
// window; before, a popover opened at the view's bottom-left corner and,
// taller or wider than the room left, ran past the window's edge and was
// cut there). The rules follow `specs/ide/popovers.md` §11.1 where they can
// on a window system that keeps pop-ups inside the window:
//
// - The popover sits on the anchor's `edge` (SwiftUI's `arrowEdge`: the
//   anchor's edge the arrow points from; nil: below), its arrow (26 × 11)
//   touching that edge.
// - Across that edge it is centred on the anchor, then shifted only as much
//   as it must to stay inside the area; the arrow stays on the anchor.
// - When it does not fit on that side it goes to the opposite side if it
//   fits there; otherwise to the side with more room, and its length along
//   that axis is cut to the room (its content is laid out smaller).
// - Never past the area's edges: it keeps `margin` points from them.

/// The placement of a popover of a given size next to an anchor (OpenViews
/// API, not SwiftUI's: in-window popovers an app draws itself use it too).
public struct PopoverFit: Equatable, Sendable {
    /// The edge of the anchor the popover sits on.
    public var edge: Edge
    /// The popover's frame including its arrow (area coordinates).
    public var frame: CGRect
    /// The arrow tip's offset along the popover's edge that faces the
    /// anchor (from its left for top/bottom, from its top for leading/trailing).
    public var arrowTip: CGFloat

    public static let arrowWidth: CGFloat = 26
    public static let arrowHeight: CGFloat = 11
    public static let margin: CGFloat = 8
    public static let cornerRadius: CGFloat = 17

    /// - Parameters:
    ///   - body: the popover's size without its arrow.
    ///   - anchor: the anchor's frame; `area`: where the popover may go
    ///     (same coordinates).
    public static func place(body: CGSize, anchor: CGRect, edge preferred: Edge?, area: CGRect) -> PopoverFit {
        let a = area.insetBy(dx: margin, dy: margin)
        let edge = preferred ?? .bottom
        let vertical = edge == .top || edge == .bottom
        let arrow = arrowHeight
        // Room on each side of the anchor.
        func room(_ e: Edge) -> CGFloat {
            switch e {
            case .top: return anchor.minY - a.minY
            case .bottom: return a.maxY - anchor.maxY
            case .leading: return anchor.minX - a.minX
            case .trailing: return a.maxX - anchor.maxX
            }
        }
        let need = (vertical ? body.height : body.width) + arrow
        var side = edge
        if room(edge) < need {
            let other = opposite(edge)
            if room(other) >= need {
                side = other
            } else {
                side = room(other) > room(edge) ? other : edge
            }
        }
        let along = max(0, min(need, room(side)))
        var size = vertical ? CGSize(width: min(body.width, a.width), height: along)
                            : CGSize(width: along, height: min(body.height, a.height))
        size.width = max(0, size.width)
        size.height = max(0, size.height)
        var origin = CGPoint.zero
        switch side {
        case .top: origin.y = anchor.minY - size.height
        case .bottom: origin.y = anchor.maxY
        case .leading: origin.x = anchor.minX - size.width
        case .trailing: origin.x = anchor.maxX
        }
        var tip: CGFloat
        if vertical {
            origin.x = min(max(anchor.midX - size.width / 2, a.minX), a.maxX - size.width)
            tip = anchor.midX - origin.x
        } else {
            origin.y = min(max(anchor.midY - size.height / 2, a.minY), a.maxY - size.height)
            tip = anchor.midY - origin.y
        }
        let span = vertical ? size.width : size.height
        let keep = min(cornerRadius, span / 2) + arrowWidth / 2
        tip = span >= 2 * keep ? min(max(tip, keep), span - keep) : span / 2
        return PopoverFit(edge: side, frame: CGRect(origin: origin, size: size), arrowTip: tip)
    }

    static func opposite(_ e: Edge) -> Edge {
        switch e {
        case .top: return .bottom
        case .bottom: return .top
        case .leading: return .trailing
        case .trailing: return .leading
        }
    }
}

/// What a popover's chrome needs from its placement (set before the
/// popover's window is made; read when it draws).
@MainActor
package final class PopoverGeometry {
    package var fit: PopoverFit?
    package init() {}
}

/// A popover's outline: a rounded body with the arrow on the side that
/// faces the anchor (nil fit: no arrow).
struct PopoverOutline: Shape {
    let fit: PopoverFit?

    func path(in r: CGRect) -> Path {
        let aw = PopoverFit.arrowWidth, ah = PopoverFit.arrowHeight
        var body = r
        if let f = fit {
            switch f.edge {
            case .bottom: body = CGRect(x: r.minX, y: r.minY + ah, width: r.width, height: r.height - ah)
            case .top: body = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height - ah)
            case .trailing: body = CGRect(x: r.minX + ah, y: r.minY, width: r.width - ah, height: r.height)
            case .leading: body = CGRect(x: r.minX, y: r.minY, width: r.width - ah, height: r.height)
            }
        }
        guard body.width > 0, body.height > 0 else { return Path() }
        var p = Path(roundedRect: body, cornerRadius: min(PopoverFit.cornerRadius, body.width / 2, body.height / 2))
        if let f = fit {
            var t = Path()
            switch f.edge {
            case .bottom:
                t.move(to: CGPoint(x: r.minX + f.arrowTip - aw / 2, y: body.minY + 0.5))
                t.addLine(to: CGPoint(x: r.minX + f.arrowTip, y: r.minY))
                t.addLine(to: CGPoint(x: r.minX + f.arrowTip + aw / 2, y: body.minY + 0.5))
            case .top:
                t.move(to: CGPoint(x: r.minX + f.arrowTip - aw / 2, y: body.maxY - 0.5))
                t.addLine(to: CGPoint(x: r.minX + f.arrowTip, y: r.maxY))
                t.addLine(to: CGPoint(x: r.minX + f.arrowTip + aw / 2, y: body.maxY - 0.5))
            case .trailing:
                t.move(to: CGPoint(x: body.minX + 0.5, y: r.minY + f.arrowTip - aw / 2))
                t.addLine(to: CGPoint(x: r.minX, y: r.minY + f.arrowTip))
                t.addLine(to: CGPoint(x: body.minX + 0.5, y: r.minY + f.arrowTip + aw / 2))
            case .leading:
                t.move(to: CGPoint(x: body.maxX - 0.5, y: r.minY + f.arrowTip - aw / 2))
                t.addLine(to: CGPoint(x: r.maxX, y: r.minY + f.arrowTip))
                t.addLine(to: CGPoint(x: body.maxX - 0.5, y: r.minY + f.arrowTip + aw / 2))
            }
            t.closeSubpath()
            p.addPath(t)
        }
        return p
    }
}
