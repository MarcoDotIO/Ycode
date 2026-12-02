import AppKit
import YcodeIDECore

/// The Start Page's field box (P-032, `StartPageMetrics`): a rounded fill
/// with Open Quickly's magnifier; the search field inside it draws no
/// bezel, focus ring, search or clear button.
final class StartPageFieldBox: NSView {
    override var isFlipped: Bool { true }

    var isDark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    /// Takes the search field's own chrome away.
    static func strip(_ f: NSSearchField) {
        f.isBordered = false
        f.isBezeled = false
        f.drawsBackground = false
        f.focusRingType = .none
        if let c = f.cell as? NSSearchFieldCell {
            c.cancelButtonCell = nil
            c.searchButtonCell = nil
            c.isBezeled = false
            c.drawsBackground = false
        }
    }

    /// Whether the field has the keyboard: the blue focus ring shows (§4).
    var showsFocusRing: Bool {
        guard let fr = window?.firstResponder else { return false }
        return subviews.contains { v in fr === v || ((fr as? NSTextView)?.delegate as? NSView) === v }
    }

    override func draw(_ dirtyRect: NSRect) {
        typealias M = StartPageMetrics
        let r = CGFloat(M.cornerRadius)
        EditorTabBarView.color(M.fill(dark: isDark)).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r).fill()
        if showsFocusRing {
            let w = CGFloat(M.focusRingWidth)
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: w / 2, dy: w / 2), xRadius: r - w / 2, yRadius: r - w / 2)
            ring.lineWidth = w
            NSColor.controlAccentColor.setStroke()
            ring.stroke()
        }
        guard let glass = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: CGFloat(M.magnifierSide) - 3, weight: .regular)) else { return }
        let side = CGFloat(M.magnifierSide)
        let box = NSRect(x: CGFloat(M.magnifierX), y: (bounds.height - side) / 2, width: side, height: side)
        let size = glass.size
        let at = NSRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height)
        EditorTabItemView.draw(glass, in: at, tint: EditorTabBarView.color(M.magnifier(dark: isDark)))
    }
}

extension WorkspaceWindowController {
    /// The new tab's Start Page takes the keyboard: its field is focused (P-032).
    func focusStartPage(_ e: SourceEditorController) {
        guard let f = e.emptyView?.field, f.window != nil else { return }
        f.window?.makeFirstResponder(f)
        e.emptyView?.fieldBox.needsDisplay = true
    }
}
