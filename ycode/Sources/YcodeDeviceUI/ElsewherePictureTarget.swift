// The live picture of a device another app shows (device-hub.md §I.19 rule
// 5): view-only, so a click on it does not touch the device but opens the
// app that does (Show in Viewer). It lies over the canvas's screen, takes
// the click, and shows the pointing hand and a tooltip saying what the click
// does.

#if os(macOS)
import AppKit

@MainActor
final class ElsewherePictureTarget: NSView {
    /// Runs on a click (mouse down and up inside).
    var onClick: (() -> Void)?
    private var pressed = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        autoresizingMask = [.width, .height]
        identifier = .init("elsewhere-picture")
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The click's words: the tooltip and the accessibility label.
    func describe(action: String) {
        toolTip = action
        setAccessibilityLabel(action)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }

    override func mouseDown(with event: NSEvent) { pressed = true }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = false }
        guard pressed, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        onClick?()
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }

    /// A click as the mouse makes it (tests).
    func click() { onClick?() }
}
#endif
