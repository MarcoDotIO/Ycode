import Foundation

/// The editor tab bar both IDEs draw (P-063, P-032; `specs/ide/parity-inventory.md`,
/// `specs/ui/control-states.md` §5 and §8, `reference-ui-2.md` §8): capsule
/// tabs in a recessed track, each with its file's glyph and name; the
/// selected tab lighter, with its × at the left end and, when pinned, the
/// pin at the right end; hovering a tab shows its × and pin in one frame and,
/// after 1.1 s, a rich tooltip (the file's name in bold, then the project
/// glyph and the group path). The tabs share the track's width equally.
///
/// Values marked **OPEN** were not measured (the editor-tab hover and pin are
/// still to observe; the bar's height is `metrics.md` §4's open question):
/// each sits in one constant here so a later spec update changes one line.
public enum EditorTabBarStyle {
    // MARK: Measured (`editor-depth-observed.md` §3, the 2026-12-01 capture)

    /// The bar's height (it spans the window).
    public static let barHeight = 32.0
    /// The recessed track's height (over the editor column only).
    public static let trackHeight = 28.0
    /// A tab capsule's height; the tabs sit 2 pt inside the track and share
    /// its width with no gap (207.5 pt each with four in an 834-pt track).
    public static let tabHeight = 24.0
    public static let tabSpacing = 0.0
    /// The space between the bar's top and the track.
    public static var trackTop: Double { (barHeight - trackHeight) / 2 }
    /// Track and unselected tabs (one colour).
    public static let darkTrack: UInt32 = 0x404040
    public static let lightTrack: UInt32 = 0xE7E8E8
    /// The bar's own band around the track ("bar edge").
    public static let darkBarEdge: UInt32 = 0x29292B
    public static let lightBarEdge: UInt32 = 0xEBEBED
    /// The label: about 11 pt; unselected up to #A9A9A9 (dark), about #747474 (light).
    public static let labelSize = 11.0
    /// The × and the pin: 18 × 18 buttons inset 3 pt from the tab's edges
    /// (× left, pin right), so their centres sit 12 pt in.
    public static let closeCentreInset = 12.0
    public static let pinCentreInset = 12.0

    // MARK: OPEN (best evidence)

    /// The track's inset from the editor column's leading and trailing edges
    /// (P-032's 8.5, measured on the 2026-11-15 ⌘T bar). OPEN.
    public static let trackInset = 8.5
    /// The selected capsule (#5D5D5D, from the 2026-11-15 bar; white in light). OPEN.
    public static let darkSelected: UInt32 = 0x5D5D5D
    public static let lightSelected: UInt32 = 0xFFFFFF
    /// The labels: the unselected greys measured; the selected one a step
    /// stronger (OPEN).
    public static func labelColor(dark: Bool, selected: Bool) -> UInt32 {
        dark ? (selected ? 0xDCDCDC : 0xA9A9A9) : (selected ? 0x262626 : 0x747474)
    }
    /// The file glyph's box and its gap to the label. OPEN.
    public static let glyphSide = 14.0
    public static let glyphToLabel = 5.0
    /// The pin glyph's box. OPEN.
    public static let pinSide = 10.0

    /// The bar's band.
    public static func barEdgeColor(dark: Bool) -> UInt32 { dark ? darkBarEdge : lightBarEdge }
    /// The track's fill.
    public static func trackColor(dark: Bool) -> UInt32 { dark ? darkTrack : lightTrack }
    /// A tab's fill: the selected one's capsule; nil for the others (they
    /// show the track).
    public static func tabFill(dark: Bool, selected: Bool) -> UInt32? {
        selected ? (dark ? darkSelected : lightSelected) : nil
    }

    /// Tab `i`'s frame in a track `width` wide holding `count` tabs (x from
    /// the track's leading edge, equal shares, `tabSpacing` between them,
    /// the track's 2-point pad around them).
    public static func tabFrame(_ i: Int, count: Int, trackWidth width: Double) -> (x: Double, width: Double) {
        let pad = (trackHeight - tabHeight) / 2
        let n = Double(max(1, count))
        let inner = max(0, width - 2 * pad - (n - 1) * tabSpacing)
        let w = inner / n
        return (pad + Double(i) * (w + tabSpacing), w)
    }

    /// The tab at `x` (from the track's leading edge), nil between tabs or
    /// outside them.
    public static func tab(at x: Double, count: Int, trackWidth width: Double) -> Int? {
        for i in 0..<count {
            let f = tabFrame(i, count: count, trackWidth: width)
            if x >= f.x && x < f.x + f.width { return i }
        }
        return nil
    }
}

/// The tab bar's motion (P-063): ⌘W collapses the closed tab from +70 to
/// +320 ms, ease-out (250 ms, `ROADMAP-1.0.md` §3 beta 6); ⌘{ / ⌘} moves the
/// selected capsule to its new tab in 5 frames. The bar itself appears and
/// goes in one frame (P-032: +140 ms, one frame). The curves are the shared
/// catalogue's (`MotionCatalog+Editor.swift`).
public enum EditorTabMotion {
    /// The closing tab's collapse (`Motion.editorTabClose`).
    public static let close = Motion.editorTabClose
    /// The selected capsule's move to the newly selected tab (`Motion.editorTabSelectionMove`).
    public static let selectionMove = Motion.editorTabSelectionMove

    /// The closing tab's width `t` seconds after the command, from `width`
    /// to nothing (the neighbours take the room as it goes).
    public static func closingWidth(_ width: Double, at t: Double, reduceMotion: Bool = false) -> Double {
        if reduceMotion { return 0 }
        let c = close
        guard t > c.start else { return width }
        guard t < c.end else { return 0 }
        return width * (1 - c.bezier.progress((t - c.start) / (c.end - c.start)))
    }

    /// The selected capsule's leading edge `t` seconds after the selection
    /// moved from `from` to `to`.
    public static func selectionX(from: Double, to: Double, at t: Double, reduceMotion: Bool = false) -> Double {
        if reduceMotion { return to }
        let c = selectionMove
        guard t < c.end else { return to }
        return from + (to - from) * c.bezier.progress(max(0, t) / (c.end - c.start))
    }
}

/// What one tab shows: its title, its glyph's file name, and the parts of
/// its rich tooltip.
public struct EditorTabDescriptor: Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        /// A file (its path) shown by the tab's focused editor.
        case file(String)
        /// A file shown by another kind of editor (project, asset catalog).
        case auxiliary(String)
        /// Another view with a title of its own (a conversation).
        case titled(String)
        /// Rename mode on a file (spec §5): the file's name, a pencil glyph.
        case rename(String)
        /// The Start Page (File ▸ New ▸ Tab, P-032).
        case startPage
        /// Nothing open.
        case empty
    }

    public var content: Content
    public var isPinned: Bool

    public init(content: Content, isPinned: Bool = false) {
        self.content = content
        self.isPinned = isPinned
    }

    /// The title on the tab: the file's name with its extension (as the
    /// window title; P-062), "Start Page", or "New Tab" (P-032: the
    /// reference titles the two tabs after ⌘T "New Tab" and "Start Page").
    public var title: String {
        switch content {
        case .file(let p), .auxiliary(let p): (p as NSString).lastPathComponent
        case .titled(let t): t
        case .rename(let name): name
        case .startPage: EditorTabTitles.startPage
        case .empty: EditorTabTitles.newTab
        }
    }

    /// The file whose glyph the tab shows (nil: the generic document glyph).
    public var glyphFileName: String? {
        switch content {
        case .file(let p), .auxiliary(let p): (p as NSString).lastPathComponent
        case .titled, .rename, .startPage, .empty: nil
        }
    }

    /// The path, when the tab shows a file.
    public var path: String? {
        switch content {
        case .file(let p), .auxiliary(let p): p
        case .titled, .rename, .startPage, .empty: nil
        }
    }
}

/// The fixed titles of the tab bar.
public enum EditorTabTitles {
    /// The rename tab's pencil (spec §5).
    public static let renameGlyph = "pencil"
    public static let startPage = "Start Page"
    public static let newTab = "New Tab"
    /// The accessibility names: the bar is a tab group of tabs (A-S-076).
    public static let barAccessibilityLabel = "Editor Tabs"
    public static let closeButton = "Close Tab"
    public static let pinned = "Pinned"
}

/// The rich tooltip of a tab (`control-states.md` §5): the file's name in
/// bold, then the project glyph and the group path ("Parity ⟩ Parity").
public struct EditorTabToolTip: Equatable, Sendable {
    public var name: String
    /// The project and its groups down to the file's group.
    public var groups: [String]

    public init(name: String, groups: [String]) {
        self.name = name
        self.groups = groups
    }

    /// The separator between the path's parts.
    public static let separator = " \u{203A} "
    /// The path line.
    public var pathLine: String { groups.joined(separator: Self.separator) }
    /// Both lines as plain text (accessibility, the plain tooltip fallback).
    public var plainText: String { pathLine.isEmpty ? name : name + "\n" + pathLine }

    /// The tooltip of the file at `path`: its name and the project's groups
    /// that hold it, outermost first (the trail of `WorkspaceChrome.jumpPath`
    /// without the file).
    public static func of(path: String, components: [(String, String)]) -> EditorTabToolTip {
        let name = (path as NSString).lastPathComponent
        return EditorTabToolTip(name: name, groups: components.dropLast().map(\.0))
    }
}

/// When a tab shows its × and pin (`control-states.md` §5): the selected
/// tab always, another tab while hovered (one frame, no bezel).
public enum EditorTabHoverControls {
    public static func shows(selected: Bool, hovered: Bool) -> Bool { selected || hovered }
}

/// The tab's pin (Ycode's own drawing, both IDEs): a push pin's outline in
/// a 10 × 10 box, y down: the head, its collar, then the needle. Filled when
/// the tab is pinned, stroked (1 point) otherwise.
public enum EditorTabPinGlyph {
    /// The outline's corners in a unit box (scale by the glyph's side).
    public static let outline: [(x: Double, y: Double)] = [
        (0.30, 0.00), (0.70, 0.00), (0.66, 0.42), (0.86, 0.62), (0.54, 0.62),
        (0.50, 1.00), (0.46, 0.62), (0.14, 0.62), (0.34, 0.42),
    ]
    public static let strokeWidth = 1.0
}
