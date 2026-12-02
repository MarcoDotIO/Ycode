import AppKit
import YcodeIDECore

/// The jump bar's segments are menus (P-074, `JumpBarSegmentMenus`): a
/// mouse-down on a path component (its icon or its title) tints it and
/// opens its menu under it in one frame; the symbol component lists the
/// document's outline with its MARK sections and kind tiles (P-075). The
/// window builds each menu (`WorkspaceWindowController+B6Tabs.swift`).
extension JumpBar {
    /// A segment of the path: a component (0 is the project) or the last
    /// item (the symbol).
    enum Segment: Equatable {
        case component(Int)
        case symbol
    }

    /// The segment under `p` (the bar's coordinates): from a component's
    /// icon to the end of its title, or the last item.
    func segment(at p: NSPoint) -> Segment? {
        // Only inside the bar's band: the segments' x ranges run the whole
        // window height otherwise (fix round 1, bug 1).
        guard bounds.contains(p) else { return nil }
        for (i, part) in pathState.parts.enumerated() {
            let views = [part.icon, part.title].compactMap { $0 }.filter { !$0.isHidden }
            guard let first = views.first, let last = views.last else { continue }
            let a = convert(first.frame, from: first.superview), b = convert(last.frame, from: last.superview)
            if p.x >= a.minX - 2 && p.x <= b.maxX + 2 { return .component(i) }
        }
        if let l = pathState.last, !l.isHidden {
            var r = convert(l.frame, from: l.superview)
            if let tile = pathState.tileView { r = r.union(convert(tile.frame, from: tile.superview)) }
            if p.x >= r.minX - 2 && p.x <= r.maxX + 2 { return .symbol }
        }
        return nil
    }

    /// The views a segment is drawn with (its tint while pressed).
    func views(of s: Segment) -> [NSView] {
        switch s {
        case .component(let i):
            guard pathState.parts.indices.contains(i) else { return [] }
            return [pathState.parts[i].icon, pathState.parts[i].title].compactMap { $0 }
        case .symbol:
            return [pathState.tileView, pathState.last].compactMap { $0 }
        }
    }

    /// The segments take the bar's mouse-downs (their labels would not).
    /// Only for points the bar itself was hit at: `super.hitTest` is nil
    /// outside the bar's frame, and the editor's text below it must keep its
    /// clicks (fix round 1, bug 1: a click in the text whose x fell inside a
    /// segment's x range opened that segment's menu).
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        guard pathState.onSegment != nil, let sv = superview else { return hit }
        if hit is NSButton || hit is NSPopUpButton { return hit }
        return segment(at: convert(point, from: sv)) != nil ? self : hit
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        guard let s = segment(at: p), let open = pathState.onSegment else { return super.mouseDown(with: event) }
        press(s, open)
    }

    /// Tints the segment, opens its menu (it returns when the menu closes),
    /// then clears the tint. Tests call it with a menu that is not shown.
    func press(_ s: Segment, _ open: (Segment, NSRect) -> Void) {
        pathState.pressed = s
        pathState.menuRequests += 1
        for v in views(of: s) { v.alphaValue = CGFloat(1 - JumpBarSegmentMenus.pressedInkDarkening) }
        let rect = views(of: s).map { convert($0.frame, from: $0.superview) }.reduce(NSRect.null) { $0.union($1) }
        open(s, rect)
        for v in views(of: s) { v.alphaValue = 1 }
        pathState.pressed = nil
    }

    /// The symbol component's kind tile (P-075): set with the symbol.
    func setSymbolTile(_ tile: SymbolTile?) {
        guard pathState.tile != tile else { return }
        pathState.tile = tile
        setPath(lastComponents)
    }
}

extension JumpBar {
    /// The assistant's mode pop-up (`editor-depth-observed.md` §1): the
    /// modes in the spec's groups with separators, each with a glyph;
    /// Counterparts and Superclasses as sub-menus (the counterpart files, or
    /// "No Items"); a mode Ycode has no data for is disabled.
    func fillModeMenu(_ pop: NSPopUpButton) {
        pop.removeAllItems()
        pop.autoenablesItems = false
        guard let menu = pop.menu else { return }
        menu.autoenablesItems = false
        let listed = Set(modes)
        var first = true
        for group in AssistantModeCatalog.groups {
            let rows = group.filter(listed.contains)
            guard !rows.isEmpty else { continue }
            if !first { menu.addItem(.separator()) }
            first = false
            for title in rows {
                let item = NSMenuItem(title: title, action: #selector(modeItemChosen(_:)), keyEquivalent: "")
                item.target = self
                item.image = NSImage(systemSymbolName: AssistantModeCatalog.glyph(title), accessibilityDescription: nil)
                item.showsImage()
                item.isEnabled = !disabledModes.contains(title)
                if AssistantModeCatalog.submenuModes.contains(title) {
                    let sub = NSMenu(title: title)
                    let files = title == "Counterparts" ? counterparts : []
                    if files.isEmpty { sub.addItem(NSMenuItem(title: "No Items", action: nil, keyEquivalent: "")) }
                    for (name, path) in files {
                        let f = NSMenuItem(title: name, action: #selector(modeCounterpartChosen(_:)), keyEquivalent: "")
                        f.target = self
                        f.representedObject = path
                        sub.addItem(f)
                    }
                    item.submenu = sub
                }
                menu.addItem(item)
            }
        }
        // Modes outside the groups (none today) keep their place at the end.
        for title in modes where !AssistantModeCatalog.groups.joined().contains(title) {
            let item = NSMenuItem(title: title, action: #selector(modeItemChosen(_:)), keyEquivalent: "")
            item.target = self
            item.isEnabled = !disabledModes.contains(title)
            menu.addItem(item)
        }
        pop.selectItem(withTitle: selectedMode)
    }

    @objc func modeItemChosen(_ item: NSMenuItem) { onPickMode?(item.title) }
    @objc func modeCounterpartChosen(_ item: NSMenuItem) {
        if let p = item.representedObject as? String { onPickCounterpart?(p) }
    }
}

/// A declaration's kind tile drawn before its name (P-075, `SymbolTile`).
final class JumpBarSymbolTileView: NSView {
    let tile: SymbolTile

    init(tile: SymbolTile) {
        self.tile = tile
        let side = CGFloat(SymbolTile.side)
        super.init(frame: NSRect(x: 0, y: 0, width: side, height: side))
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([widthAnchor.constraint(equalToConstant: side), heightAnchor.constraint(equalToConstant: side)])
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: SymbolTile.side, height: SymbolTile.side) }

    override func draw(_ dirtyRect: NSRect) {
        Self.draw(tile, in: bounds)
    }

    /// The tile: a rounded square in its tint with the white letter centred.
    static func draw(_ tile: SymbolTile, in r: NSRect) {
        EditorTabBarView.color(tile.color).setFill()
        let radius = CGFloat(SymbolTile.cornerRadius)
        NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: CGFloat(SymbolTile.letterSize), weight: .bold), .foregroundColor: NSColor.white]
        let s = NSAttributedString(string: tile.letter, attributes: attrs)
        let size = s.size()
        s.draw(at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2))
    }

    /// The tile as a menu image.
    static func image(_ tile: SymbolTile) -> NSImage {
        let side = CGFloat(SymbolTile.side)
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { r in
            draw(tile, in: r)
            return true
        }
    }
}

/// Builds `NSMenu`s from the shared rows (`JumpBarMenuItem`).
@MainActor
enum JumpBarMenuBuilder {
    /// The menu for `items`; `choose` runs a row's action.
    static func menu(_ title: String, _ items: [JumpBarMenuItem], target: JumpBarMenuTarget) -> NSMenu {
        let m = NSMenu(title: title)
        m.autoenablesItems = false
        for item in items { m.addItem(menuItem(item, target: target)) }
        return m
    }

    static func menuItem(_ item: JumpBarMenuItem, target: JumpBarMenuTarget) -> NSMenuItem {
        switch item.kind {
        case .separator: return .separator()
        case .heading: return .sectionHeader(title: item.title)
        case .item, .submenu: break
        }
        let i = NSMenuItem(title: item.title, action: #selector(JumpBarMenuTarget.chosen(_:)), keyEquivalent: "")
        i.target = target
        i.isEnabled = item.isEnabled
        i.state = item.isChecked ? .on : .off
        i.indentationLevel = min(15, item.indent)
        i.representedObject = JumpBarMenuTarget.Box(item.action)
        if item.isBold {
            // A MARK section: bold, after a red flag (§7).
            i.attributedTitle = NSAttributedString(string: item.title, attributes: [.font: NSFont.menuFont(ofSize: 0).bold])
        }
        if let tile = item.tile {
            i.image = JumpBarSymbolTileView.image(tile)
        } else if let g = item.glyphName {
            if g == SourceMark.todoGlyph {
                i.image = TodoGlyphImage.image
            } else if g == SourceMark.flagGlyph {
                i.image = NSImage(systemSymbolName: g, accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(paletteColors: [EditorTabBarView.color(SourceMark.flagColor)]))
            } else if g == "folder" {
                i.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            } else if let fg = NavigatorRowImages.fileGlyph(g, box: FileGlyphs.Size(width: 14, height: 14)) {
                let img = fg.image, tint = fg.tint
                i.image = NSImage(size: img.size, flipped: false) { r in
                    tint.setFill()
                    r.fill()
                    img.draw(in: r, from: .zero, operation: .destinationIn, fraction: 1)
                    return true
                }
            } else {
                i.image = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
            }
        }
        if i.image != nil { i.showsImage() }
        if item.kind == .submenu {
            i.action = nil
            i.submenu = menu(item.title, item.children, target: target)
        }
        return i
    }
}

/// The target of the jump bar's menu rows: it runs the chosen row's action.
@MainActor
final class JumpBarMenuTarget: NSObject {
    final class Box: NSObject {
        let action: JumpBarMenuItem.Action
        init(_ a: JumpBarMenuItem.Action) { action = a }
    }

    let perform: (JumpBarMenuItem.Action) -> Void

    init(_ perform: @escaping (JumpBarMenuItem.Action) -> Void) {
        self.perform = perform
    }

    @objc func chosen(_ sender: NSMenuItem) {
        if let b = sender.representedObject as? Box { perform(b.action) }
    }
}

private extension NSFont {
    /// The font's bold face.
    var bold: NSFont { NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask) }
}

extension NSMenuItem {
    /// Keeps the item's image visible. Linked against the macOS 27 SDK,
    /// AppKit hides menu item images unless an item asks for them
    /// (`preferredImageVisibility`, default automatic): the kind tiles,
    /// the MARK flag and the to-do glyph were set but not drawn
    /// (fix round 3). The property is AppKit's own, so tests read it.
    func showsImage() {
        if #available(macOS 27, *) { preferredImageVisibility = .visible }
    }

    /// Whether AppKit is asked to draw the item's image (tests).
    var asksForImage: Bool {
        guard image != nil else { return false }
        if #available(macOS 27, *) { return preferredImageVisibility == .visible }
        return true
    }
}

/// A to-do row's glyph (`TodoGlyph`) as a menu image.
@MainActor
enum TodoGlyphImage {
    static let image: NSImage = {
        let side = CGFloat(TodoGlyph.side)
        return NSImage(size: NSSize(width: side, height: side), flipped: true) { _ in
            EditorTabBarView.color(TodoGlyph.color).setFill()
            for (x, y, w, h) in TodoGlyph.rects {
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: min(w, h) / 2, yRadius: min(w, h) / 2).fill()
            }
            return true
        }
    }()
}
