import Foundation
import OVPlatform
#if OPENVIEWS_RENAMED
import OpenViewsCore
#else
import SwiftUICore
#endif

// Pointer shapes (B6-OPENVIEWS; SwiftUI's `pointerStyle(_:)`, public
// documentation, macOS 15): the pointer takes a view's shape while it is
// over the view. The deepest view with a style under the pointer wins;
// over none the pointer is the arrow. While a button is held the shape does
// not change (a divider dragged past its band keeps the resize arrows) and
// is settled again on release. The desktop's cursor theme draws the shapes.

/// A pointer shape.
public struct PointerStyle: Hashable, Sendable {
    let cursor: PlatformCursor

    /// The arrow.
    public static let `default` = PointerStyle(cursor: .arrow)
    /// The text I-beam.
    public static let horizontalText = PointerStyle(cursor: .iBeam)
    /// A link (the pointing hand).
    public static let link = PointerStyle(cursor: .pointingHand)
    /// A divider between columns: left and right arrows.
    public static let columnResize = PointerStyle(cursor: .resizeLeftRight)
    /// A divider between rows: up and down arrows.
    public static let rowResize = PointerStyle(cursor: .resizeUpDown)
    public static let rectSelection = PointerStyle(cursor: .crosshair)
    public static let grabIdle = PointerStyle(cursor: .move)
    public static let grabActive = PointerStyle(cursor: .move)

    /// A divider resized along `directions` (columnResize and rowResize, by axis).
    public static func columnResize(directions: HorizontalDirection.Set) -> PointerStyle { .columnResize }
    public static func rowResize(directions: VerticalDirection.Set) -> PointerStyle { .rowResize }
}

/// A horizontal direction (for `PointerStyle.columnResize(directions:)`).
public enum HorizontalDirection: Hashable, Sendable {
    case leading, trailing
    public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let leading = Set(rawValue: 1)
        public static let trailing = Set(rawValue: 2)
        public static let all: Set = [.leading, .trailing]
    }
}

/// A vertical direction (for `PointerStyle.rowResize(directions:)`).
public enum VerticalDirection: Hashable, Sendable {
    case up, down
    public struct Set: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let up = Set(rawValue: 1)
        public static let down = Set(rawValue: 2)
        public static let all: Set = [.up, .down]
    }
}

/// The views with a pointer style under the pointer, and the shape shown.
@MainActor
package final class PointerStyleCenter {
    private var inside: [ObjectIdentifier: (depth: Int, style: PointerStyle)] = [:]
    private var pressed = false
    package private(set) var current = PointerStyle.default
    /// Sets the platform's cursor (the app host connects it).
    package var apply: (PlatformCursor) -> Void = { _ in }

    package init() {}

    func enter(_ owner: ObjectIdentifier, depth: Int, style: PointerStyle) {
        inside[owner] = (depth, style)
        settle()
    }

    func leave(_ owner: ObjectIdentifier) {
        guard inside.removeValue(forKey: owner) != nil else { return }
        settle()
    }

    /// A button went down or every button came up.
    package func pointerPressed(_ isPressed: Bool) {
        guard isPressed != pressed else { return }
        pressed = isPressed
        if !isPressed { settle() }
    }

    private func settle() {
        guard !pressed else { return }
        let style = inside.values.max(by: { $0.depth < $1.depth })?.style ?? .default
        guard style != current else { return }
        current = style
        apply(style.cursor)
    }
}

/// Hover state of one view with a pointer style.
@MainActor
final class PointerStyleState: HoverHandling {
    var style: PointerStyle?
    var depth = 0
    weak var services: WindowServices?
    private var isInside = false

    nonisolated func hover(location: CGPoint?, frame: CGRect) {
        MainActor.assumeIsolated { hoverOnMain(location != nil) }
    }

    private func hoverOnMain(_ over: Bool) {
        guard let center = services?.pointerStyles else { return }
        isInside = over
        if over, let style { center.enter(ObjectIdentifier(self), depth: depth, style: style) } else {
            center.leave(ObjectIdentifier(self))
        }
    }

    func update() {
        guard isInside, let center = services?.pointerStyles else { return }
        if let style { center.enter(ObjectIdentifier(self), depth: depth, style: style) } else { center.leave(ObjectIdentifier(self)) }
    }

    func removed() { services?.pointerStyles.leave(ObjectIdentifier(self)) }
}

struct PointerStyleModifier: PrimitiveModifier {
    let style: PointerStyle?

    private func sync(_ node: ViewNode) {
        let s = (node.primitiveState as? PointerStyleState) ?? PointerStyleState()
        node.primitiveState = s
        s.style = style
        s.services = node.environment._windowServices
        var d = 0
        var p = node.parent
        while let q = p {
            d += 1
            p = q.parent
        }
        s.depth = d
        s.update()
    }

    func _inserted(node: ViewNode) { sync(node) }
    func _updated(old: PointerStyleModifier, node: ViewNode) { sync(node) }
    func _removed(node: ViewNode) { (node.primitiveState as? PointerStyleState)?.removed() }
}

extension View {
    /// The pointer's shape while it is over this view (nil: the arrow, or
    /// the shape of a view around this one).
    public func pointerStyle(_ style: PointerStyle?) -> some View {
        modifier(PointerStyleModifier(style: style))
    }
}
