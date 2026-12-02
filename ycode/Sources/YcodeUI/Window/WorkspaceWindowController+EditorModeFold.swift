import AppKit
import ObjectiveC
import YcodeIDECore

/// The editor-mode group folded into one Editor Mode pop-up
/// (`window-layout.md` §2, beta 6): the first thing the toolbar gives up as
/// the window narrows (1350 points with both areas shown; earlier when the
/// title's subtitle is long), before the scheme's titles. The pop-up shows
/// the current mode's glyph with up/down chevrons; its menu lists the modes,
/// the current one checked. The toolbar item keeps its identifier, rank and
/// "»" entry; only its view changes (`ToolbarFit.editorModesFolded`).
extension WorkspaceWindowController {
    private static var foldKey = 0

    /// The folded pop-up (made once).
    var foldedEditorModesControl: NSPopUpButton {
        if let b = objc_getAssociatedObject(self, &Self.foldKey) as? NSPopUpButton { return b }
        let b = NSPopUpButton(frame: .zero, pullsDown: true)
        b.isBordered = false
        (b.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow
        b.imagePosition = .imageOnly
        b.setAccessibilityLabel("Editor Mode")
        b.toolTip = "Editor Mode"
        objc_setAssociatedObject(self, &Self.foldKey, b, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        refreshFoldedEditorModes()
        return b
    }

    /// Whether the toolbar shows the folded pop-up now (tests).
    public var editorModesAreFolded: Bool {
        guard let b = objc_getAssociatedObject(self, &Self.foldKey) as? NSPopUpButton else { return false }
        return editorModesToolbarItem?.view === b
    }

    var editorModesToolbarItem: NSToolbarItem? {
        window?.toolbar?.items.first { $0.itemIdentifier == Self.editorModesID }
    }

    /// Shows the folded pop-up (true) or the three segments. Not inside
    /// the window's own frame change (AppKit lays the toolbar out around
    /// it): the next fit does it.
    func setEditorModesFolded(_ folded: Bool) {
        guard let item = editorModesToolbarItem else { return }
        let view: NSView = folded ? foldedEditorModesControl : toolbarControls.editorModes
        guard item.view !== view else { return }
        guard !Self.fittingInResize else {
            toolbarControls.fitNeedsUnstick = true
            return
        }
        if folded { refreshFoldedEditorModes() }
        item.view = view
    }

    /// The pop-up's glyph and rows follow the current mode.
    func refreshFoldedEditorModes() {
        guard let b = objc_getAssociatedObject(self, &Self.foldKey) as? NSPopUpButton else { return }
        let mode = activeEditorMode
        let menu = NSMenu(title: "Editor Mode")
        let title = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        title.image = Self.foldedModeImage(symbol: ToolbarOverflow.foldedModeSymbol(activeMode: mode?.rawValue))
        menu.addItem(title)
        for (m, s) in zip(EditorMode.allCases, ToolbarOverflow.segments(.editorModes)) {
            let i = NSMenuItem(title: s.title, action: #selector(editorModeMenuChosen(_:)), keyEquivalent: "")
            i.target = self
            i.tag = m.rawValue
            i.image = NSImage(systemSymbolName: s.symbol, accessibilityDescription: nil)
            i.state = m == mode ? .on : .off
            menu.addItem(i)
        }
        b.menu = menu
        b.invalidateIntrinsicContentSize()
    }

    /// The mode's glyph and, after it, the up/down chevrons, as one
    /// template image (the toolbar tints it).
    static func foldedModeImage(symbol: String) -> NSImage? {
        guard let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 15, weight: .regular)),
              let chevrons = NSImage(systemSymbolName: ToolbarOverflow.foldedChevronSymbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 9, weight: .semibold)) else { return nil }
        let gap: CGFloat = 3
        let size = NSSize(width: ceil(glyph.size.width + gap + chevrons.size.width), height: ceil(max(glyph.size.height, chevrons.size.height)))
        let image = NSImage(size: size, flipped: false) { _ in
            glyph.draw(in: NSRect(x: 0, y: (size.height - glyph.size.height) / 2, width: glyph.size.width, height: glyph.size.height))
            chevrons.draw(in: NSRect(x: glyph.size.width + gap, y: (size.height - chevrons.size.height) / 2,
                                     width: chevrons.size.width, height: chevrons.size.height))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Editor Mode"
        return image
    }
}
